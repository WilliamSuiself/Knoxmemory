import { AppStore } from '../viewmodel/AppStore';
import { AppColors, AppSizes } from '../common/AppTheme';
import { PetSprite } from '../components/PetSprite';
import { NewContextDialog } from '../components/NewContextDialog';
import { CtxInfo, infoOf, PRIVATE_INFO } from '../model/Contexts';
import { ChatReply, idOf, JsonMap, KnoxException, Msg, PetMood, persona } from '../model/Types';

@Component
export struct HomeTab {
  private store: AppStore = AppStore.getInstance();
  @State tick: number = 0;
  @State input: string = '';
  @State msgs: Msg[] = [];
  @State teach: boolean = false;
  @State toPrivate: boolean = false;
  @State busy: boolean = false;
  @State showNamePrompt: boolean = false;
  @State nameInput: string = '';
  @State showRoleEditor: boolean = false;
  @State roleInput: string = '';
  @State showWhy: boolean = false;
  @State whyText: string = '';
  private unsubscribe: (() => void) | null = null;
  private scroller: Scroller = new Scroller();
  private askedName = false;
  /** Per-context chat history, keyed by spaceId (-1 = private), mirroring the
   *  Flutter `_chats` map so switching contexts keeps each conversation. */
  private chatCache: Map<number, Msg[]> = new Map();

  private newContextController: CustomDialogController = new CustomDialogController({
    builder: NewContextDialog({ onError: (msg: string) => this.toast(msg) }),
  });

  aboutToAppear(): void {
    this.unsubscribe = this.store.subscribe(() => this.tick++);
    if (this.store.settings.name.length === 0) {
      this.askedName = true;
      this.showNamePrompt = true;
    }
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
  }

  private toast(s: string): void {
    this.getUIContext().getPromptAction().showToast({ message: s, duration: 2500 });
  }

  private spaceKey(): number {
    return this.store.settings.spaceId ?? -1;
  }

  /** `this.store.activeSpace` is nullable; avoid `?.[...]` (unsupported) by checking first. */
  private spaceName(fallback: string): string {
    const sp = this.store.activeSpace;
    if (sp == null) return fallback;
    const n = sp['name'];
    return n == null ? fallback : `${n}`;
  }

  private spaceProjectId(): string | undefined {
    const sp = this.store.activeSpace;
    if (sp == null) return undefined;
    const p = sp['project_id'];
    return p == null ? undefined : `${p}`;
  }

  private activeInfo(): CtxInfo {
    return infoOf(this.store.activeSpace);
  }

  /** Switch context inline (chips), mirroring Flutter's _switchTo(): the chat
   *  history is stashed per context, teach mode resets, and the pet greets
   *  with the context-specific greeting. */
  private async switchTo(id: number | null): Promise<void> {
    if (id === this.store.settings.spaceId) return;
    this.chatCache.set(this.spaceKey(), this.msgs);
    await this.store.setSpace(id);
    const cached = this.chatCache.get(id ?? -1);
    this.msgs = cached ?? [];
    this.teach = false;
    const info = infoOf(this.store.activeSpace);
    const role = this.store.settings.roleName;
    const who = role.length === 0 ? 'friend' : role;
    this.store.flash(PetMood.Notified, info.greeting.replace('{name}', who), 3);
  }

  private async send(): Promise<void> {
    const text = this.input.trim();
    const client = this.store.client;
    if (text.length === 0 || client === null || this.busy) return;
    const s = this.store.settings;
    this.input = '';
    this.msgs.push(new Msg(true, text));
    this.busy = true;
    try {
      if (this.teach) {
        this.store.hold(PetMood.Noting, 'Writing it down...');
        const shared = !this.toPrivate && s.spaceId != null;
        const who = s.roleName.length === 0 ? 'Someone' : s.roleName;
        const r = await client.remember(shared ? `${who} said: ${text}` : text, shared ? s.spaceId : null);
        const action = r['action'] ?? r['write_action'];
        const where = shared ? `"${this.spaceName('shared space')}"` : 'my private memory';
        const contested = r['contested'];
        const note = Array.isArray(contested) && contested.length > 0
          ? '\nThis differs from what another member said. I put both in Memory > Conflicts so the admin can decide.' : '';
        this.msgs.push(new Msg(false, `Got it (saved to ${where}${action != null ? ` · ${action}` : ''}).${note}`));
        this.store.flash(PetMood.Checking, `Woof! Saved to ${where}.`, 2);
      } else {
        this.store.hold(PetMood.Thinking, 'Let me think...');
        const history = this.msgs.filter(m => m.text.length > 0).slice(-8);
        const messages: JsonMap[] = [];
        const sysMsg: JsonMap = {};
        sysMsg['role'] = 'system';
        sysMsg['content'] = persona(s.roleName, this.store.activeSpace == null ? null : this.spaceName(''), this.activeInfo().tone);
        messages.push(sysMsg);
        for (const m of history) {
          const item: JsonMap = {};
          item['role'] = m.mine ? 'user' : 'assistant';
          item['content'] = m.text;
          messages.push(item);
        }
        const r: ChatReply = await client.chat(messages, `${s.sessionId}-${s.spaceId ?? 'private'}`, this.spaceProjectId());
        this.msgs.push(new Msg(false, r.text, r));
        this.store.flash(r.injected.length > 0 ? PetMood.Reading : PetMood.Standing, r.text, 2);
      }
    } catch (e) {
      const msg = e instanceof KnoxException ? e.message : `${e}`;
      this.store.say(`Whimper... something went wrong: ${msg}`);
      this.toast(msg);
    } finally {
      this.busy = false;
      this.msgs = this.msgs.slice();
      setTimeout((): void => { this.scroller.scrollEdge(Edge.Bottom); }, 80);
    }
  }

  /** Pin an assistant answer into the shared context, mirroring Flutter's
   *  _saveNote(): "<role> saved this note: <text>". */
  private async saveNote(m: Msg): Promise<void> {
    const client = this.store.client;
    const s = this.store.settings;
    if (!client || s.spaceId == null) return;
    const who = s.roleName.length === 0 ? 'Someone' : s.roleName;
    try {
      this.store.hold(PetMood.Noting, 'Pinning that note...');
      await client.remember(`${who} saved this note: ${m.text}`, s.spaceId);
      this.store.flash(PetMood.Checking, `Saved to "${this.spaceName('')}".`, 2);
    } catch (e) {
      this.toast(e instanceof KnoxException ? e.message : `${e}`);
    }
  }

  private async why(reply: ChatReply): Promise<void> {
    const client = this.store.client;
    if (!client || !reply.callId) return;
    this.store.hold(PetMood.Checking, 'Let me check which memories I used...');
    try {
      const e = await client.explain(reply.callId);
      this.whyText = this.pretty(e);
      this.showWhy = true;
    } catch (err) {
      this.toast(err instanceof KnoxException ? err.message : `${err}`);
    } finally {
      this.store.say('Anything else you want to ask?');
    }
  }

  private pretty(v: Object | null, depth: number = 0): string {
    const pad = '  '.repeat(depth);
    if (v == null) return `${pad}null`;
    if (Array.isArray(v)) return (v as Object[]).map(e => `${pad}- ${typeof e === 'object' && e !== null ? `\n${this.pretty(e, depth + 1)}` : e}`).join('\n');
    if (typeof v === 'object') {
      const m = v as JsonMap;
      return Object.keys(m).map(k => `${pad}${k}: ${typeof m[k] === 'object' && m[k] !== null ? `\n${this.pretty(m[k], depth + 1)}` : m[k]}`).join('\n');
    }
    return `${pad}${v}`;
  }

  private openRoleEditor(): void {
    const s = this.store.settings;
    if (s.spaceId == null) {
      // Private context: editing the default name, same as Flutter.
      this.nameInput = s.name;
      this.showNamePrompt = true;
    } else {
      this.roleInput = s.roleNames.get(s.spaceId) ?? '';
      this.showRoleEditor = true;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // Invisible node whose key reads `tick` so this component re-renders on every
      // store.subscribe() emit, without remounting (and resetting) the real content below.
      Text('').width(0).height(0).opacity(this.tick >= 0 ? 0 : 0)
      Column() {
        this.ContextChips()
        this.ContextInfoRow()
        this.PetArea()
        this.ChatList()
        if (this.teach && this.store.settings.spaceId != null) this.SaveToRow()
        this.InputBar()
      }
      .width('100%').height('100%')

      if (this.showNamePrompt) this.NameSheet()
      if (this.showRoleEditor) this.RoleSheet()
      if (this.showWhy) this.WhySheet()
    }
    .width('100%').height('100%')
  }

  /** Horizontal scrolling context chips, mirroring the Flutter chip row:
   *  Private + one colored chip per space + a "+ New" creation chip. */
  @Builder ContextChips() {
    Row() {
      Scroll() {
        Row({ space: 8 }) {
          this.CtxChip('Private', PRIVATE_INFO, this.store.settings.spaceId == null)
          ForEach(this.store.spaces, (sp: JsonMap) => {
            this.CtxChip(`${sp['name']}`, infoOf(sp), idOf(sp) === this.store.settings.spaceId, idOf(sp))
          }, (sp: JsonMap) => `${idOf(sp)}`)
          Text('+ New')
            .fontSize(12)
            .fontColor(AppColors.TEXT_SECONDARY)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(AppColors.SURFACE)
            .borderRadius(14)
            .onClick(() => this.newContextController.open())
        }
        .padding({ left: 12, right: 4, top: 8, bottom: 4 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .layoutWeight(1)

      Text('🔑').fontSize(16).padding(8).onClick(() => this.store.setKey(''))
    }
    .width('100%')
  }

  @Builder CtxChip(label: string, info: CtxInfo, selected: boolean, spaceId: number | null = null) {
    Row() {
      Text(info.icon).fontSize(12)
      Text(label).fontSize(12).margin({ left: 4 })
        .fontColor(selected ? Color.White : AppColors.TEXT_PRIMARY)
        .maxLines(1)
    }
    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
    .backgroundColor(selected ? info.color : AppColors.SURFACE)
    .borderRadius(14)
    .onClick(() => { this.switchTo(spaceId); })
  }

  /** Second row: typed icon + context name + editable per-context role name. */
  @Builder ContextInfoRow() {
    Row({ space: 4 }) {
      Text(this.activeInfo().icon).fontSize(12)
      Text(this.store.settings.spaceId == null ? 'Private' : this.spaceName(''))
        .fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.activeInfo().color)
      Text(`as ${this.store.settings.roleName.length === 0 ? '...' : this.store.settings.roleName}  ✎`)
        .fontSize(11).fontColor(AppColors.TEXT_SECONDARY).margin({ left: 6 })
        .onClick(() => this.openRoleEditor())
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 2, bottom: 2 })
  }

  // Compact row layout: small pet icon on the left, bubble text beside it,
  // so the animation no longer squeezes the conversation off the screen.
  @Builder PetArea() {
    Row() {
      PetSprite({ mood: this.store.pet.mood, spriteSize: 48 })
        .margin({ left: 12, right: 10 })
      if (this.store.pet.bubble) {
        Text(this.store.pet.bubble)
          .fontSize(13)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor(AppColors.SURFACE)
          .borderRadius(14)
          .border({ width: 1.2, color: this.activeInfo().color })
          .layoutWeight(1)
          .shadow({ radius: 4, color: '#1A000000' })
      } else {
        Blank().layoutWeight(1)
      }
    }
    .width('100%')
    .height(56)
    .padding({ right: 12 })
  }

  @Builder ChatList() {
    Scroll(this.scroller) {
      Column({ space: 6 }) {
        ForEach(this.msgs, (m: Msg, i: number) => {
          Row() {
            Column() {
              Text(m.text).fontSize(14).fontColor(AppColors.TEXT_PRIMARY)
              if (!m.mine && this.store.settings.spaceId != null && m.reply != null) {
                Text('📌 Save to this context')
                  .fontSize(11).fontColor(AppColors.ACCENT).margin({ top: 6 })
                  .onClick(() => this.saveNote(m))
              }
              if (m.reply && m.reply.injected.length > 0) {
                Text(`🧠 Used ${m.reply.injected.length} memories · tap to see why`)
                  .fontSize(11).fontColor(AppColors.DANGER).margin({ top: 4 })
                  .onClick(() => this.why(m.reply!))
              }
            }
            .alignItems(HorizontalAlign.Start)
            .padding(10)
            .constraintSize({ maxWidth: '78%' })
            .backgroundColor(m.mine ? AppColors.MINE_BUBBLE : AppColors.SURFACE)
            .borderRadius(14)
          }
          .width('100%')
          .justifyContent(m.mine ? FlexAlign.End : FlexAlign.Start)
        }, (m: Msg, i: number) => `${i}`)
      }
      .width('100%')
      .padding({ left: 12, right: 12 })
    }
    .layoutWeight(1)
    .align(Alignment.Top)
  }

  @Builder SaveToRow() {
    Row({ space: 8 }) {
      Text('Save to: ').fontSize(13).fontColor(AppColors.TEXT_SECONDARY)
      Text(this.spaceName('Space'))
        .fontSize(12)
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .backgroundColor(this.toPrivate ? AppColors.SURFACE : AppColors.ACCENT)
        .fontColor(this.toPrivate ? AppColors.TEXT_SECONDARY : Color.White)
        .borderRadius(12)
        .onClick(() => this.toPrivate = false)
      Text('Just me')
        .fontSize(12)
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .backgroundColor(this.toPrivate ? AppColors.ACCENT : AppColors.SURFACE)
        .fontColor(this.toPrivate ? Color.White : AppColors.TEXT_SECONDARY)
        .borderRadius(12)
        .onClick(() => this.toPrivate = true)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 4, bottom: 4 })
  }

  @Builder InputBar() {
    Row({ space: 6 }) {
      Text(this.teach ? '📝' : '💬')
        .fontSize(18)
        .padding(10)
        .backgroundColor(this.teach ? AppColors.ACCENT : AppColors.SURFACE)
        .borderRadius(20)
        .onClick(() => this.teach = !this.teach)
      TextInput({ placeholder: this.teach ? 'Tell Bern something to remember...' : 'Ask Bern...', text: this.input })
        .layoutWeight(1)
        .backgroundColor(AppColors.SURFACE)
        .borderRadius(20)
        .onChange((v: string) => this.input = v)
        .onSubmit(() => this.send())
        .onFocus((): void => {
          // Keyboard opening resizes the window (KeyboardAvoidMode.RESIZE) and
          // the compressed list can land mid-conversation; re-pin to the latest.
          setTimeout((): void => { this.scroller.scrollEdge(Edge.Bottom); }, 350);
        })
      Text(this.busy ? '…' : '➤')
        .fontSize(18)
        .fontColor(Color.White)
        .padding(10)
        .backgroundColor(AppColors.ACCENT)
        .borderRadius(20)
        .onClick(() => { if (!this.busy) this.send(); })
    }
    .width('100%')
    .padding(10)
  }

  @Builder NameSheet() {
    Column() {
      Text('What should Bern call you?').fontSize(17).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).margin({ top: 20 })
      TextInput({ placeholder: 'Your name, e.g. Leo', text: this.nameInput })
        .width('86%').margin({ top: 16 })
        .onChange((v: string) => this.nameInput = v)
      Button('OK').width('86%').margin({ top: 16 }).backgroundColor(AppColors.ACCENT).fontColor(Color.White)
        .onClick(async () => {
          if (this.nameInput.trim().length > 0) await this.store.setName(this.nameInput.trim());
          this.showNamePrompt = false;
        })
    }
    .width('100%').padding({ bottom: 24 })
    .backgroundColor(AppColors.SURFACE)
    .borderRadius({ topLeft: AppSizes.SHEET_RADIUS, topRight: AppSizes.SHEET_RADIUS })
    .position({ x: 0, y: '55%' })
    .height('45%')
  }

  /** Per-space role name editor, mirroring Flutter's _editRole() dialog. */
  @Builder RoleSheet() {
    Column() {
      Row() {
        Text(`Your name in "${this.spaceName('this context')}"`).fontSize(16).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).layoutWeight(1)
        Text('✕').fontSize(16).fontColor(AppColors.TEXT_SECONDARY).onClick(() => this.showRoleEditor = false)
      }.width('100%').padding(16)
      TextInput({ placeholder: 'e.g. Leo (PM). Empty = default name', text: this.roleInput })
        .width('86%')
        .onChange((v: string) => this.roleInput = v)
      Button('OK').width('86%').margin({ top: 16 }).backgroundColor(AppColors.ACCENT).fontColor(Color.White)
        .onClick(async () => {
          const id = this.store.settings.spaceId;
          if (id != null) await this.store.setRoleName(id, this.roleInput);
          this.showRoleEditor = false;
        })
    }
    .width('100%').padding({ bottom: 24 })
    .backgroundColor(AppColors.SURFACE)
    .borderRadius({ topLeft: AppSizes.SHEET_RADIUS, topRight: AppSizes.SHEET_RADIUS })
    .position({ x: 0, y: '55%' })
    .height('45%')
  }

  @Builder WhySheet() {
    Column() {
      Row() {
        Text('Why this answer').fontSize(16).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).layoutWeight(1)
        Text('✕').fontSize(16).fontColor(AppColors.TEXT_SECONDARY).onClick(() => this.showWhy = false)
      }.width('100%').padding(16)
      Scroll() {
        Text(this.whyText).fontSize(13).fontColor(AppColors.TEXT_SECONDARY).copyOption(CopyOptions.LocalDevice)
      }.layoutWeight(1).padding({ left: 16, right: 16 })
    }
    .width('100%')
    .backgroundColor(AppColors.SURFACE)
    .borderRadius({ topLeft: AppSizes.SHEET_RADIUS, topRight: AppSizes.SHEET_RADIUS })
    .position({ x: 0, y: '30%' })
    .height('70%')
  }
}
