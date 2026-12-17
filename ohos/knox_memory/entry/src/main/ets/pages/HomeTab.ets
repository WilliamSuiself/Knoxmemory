import { AppStore } from '../viewmodel/AppStore';
import { AppColors, AppSizes } from '../common/AppTheme';
import { PetSprite } from '../components/PetSprite';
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
  @State showContextPicker: boolean = false;
  @State showNamePrompt: boolean = false;
  @State nameInput: string = '';
  @State showWhy: boolean = false;
  @State whyText: string = '';
  private unsubscribe: (() => void) | null = null;
  private scroller: Scroller = new Scroller();
  private askedName = false;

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
        const who = s.name.length === 0 ? 'Someone' : s.name;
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
        sysMsg['content'] = persona(s.name, this.store.activeSpace == null ? null : this.spaceName(''));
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

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // Invisible node whose key reads `tick` so this component re-renders on every
      // store.subscribe() emit, without remounting (and resetting) the real content below.
      Text('').width(0).height(0).opacity(this.tick >= 0 ? 0 : 0)
      Column() {
        this.TopBar()
        this.PetArea()
        this.ChatList()
        if (this.teach && this.store.settings.spaceId != null) this.SaveToRow()
        this.InputBar()
      }
      .width('100%').height('100%')

      if (this.showContextPicker) this.ContextSheet()
      if (this.showNamePrompt) this.NameSheet()
      if (this.showWhy) this.WhySheet()
    }
    .width('100%').height('100%')
  }

  @Builder TopBar() {
    Row() {
      Row() {
        Text(this.store.settings.spaceId == null ? '🔒' : '👪').fontSize(14)
        Text(this.store.settings.spaceId == null ? 'Private memory' : this.spaceName(`Space #${this.store.settings.spaceId}`))
          .fontSize(13).fontColor(AppColors.TEXT_PRIMARY).margin({ left: 6 })
      }
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .backgroundColor(AppColors.SURFACE)
      .borderRadius(16)
      .onClick(() => this.showContextPicker = true)

      if (this.store.settings.name.length > 0) {
        Text(`as ${this.store.settings.name}`).fontSize(11).fontColor(AppColors.TEXT_MUTED).margin({ left: 8 })
      }
      Blank()
      Text('🔑').fontSize(16).padding(8).onClick(() => this.store.setKey(''))
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8 })
  }

  @Builder PetArea() {
    Stack({ alignContent: Alignment.Bottom }) {
      PetSprite({ mood: this.store.pet.mood, spriteSize: 220 })
      if (this.store.pet.bubble) {
        Text(this.store.pet.bubble)
          .fontSize(14)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .backgroundColor(AppColors.SURFACE)
          .borderRadius(16)
          .margin({ left: 24, right: 24 })
          .position({ x: 0, y: 0 })
          .shadow({ radius: 6, color: '#1A000000' })
      }
    }
    .width('100%')
    .height(230)
  }

  @Builder ChatList() {
    Scroll(this.scroller) {
      Column({ space: 6 }) {
        ForEach(this.msgs, (m: Msg, i: number) => {
          Row() {
            Column() {
              Text(m.text).fontSize(14).fontColor(AppColors.TEXT_PRIMARY)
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

  @Builder ContextSheet() {
    Column() {
      Row() {
        Text('Switch context').fontSize(16).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).layoutWeight(1)
        Text('✕').fontSize(16).fontColor(AppColors.TEXT_SECONDARY).onClick(() => this.showContextPicker = false)
      }.width('100%').padding(16)

      List() {
        ListItem() {
          Row() {
            Text('🔒').fontSize(16)
            Text('Private memory only').fontSize(14).fontColor(AppColors.TEXT_PRIMARY).margin({ left: 10 })
          }.width('100%').padding(14)
        }
        .onClick(async () => {
          await this.store.setSpace(null);
          this.showContextPicker = false;
          this.store.say('Just us two now: only your private memory.');
        })

        ForEach(this.store.spaces, (sp: JsonMap) => {
          ListItem() {
            Row() {
              Text('👪').fontSize(16)
              Column() {
                Text(`${sp['name']}`).fontSize(14).fontColor(AppColors.TEXT_PRIMARY)
                Text(`${sp['role'] ?? ''}`).fontSize(11).fontColor(AppColors.TEXT_MUTED)
              }.alignItems(HorizontalAlign.Start).margin({ left: 10 })
            }.width('100%').padding(14)
          }
          .onClick(async () => {
            await this.store.setSpace(idOf(sp));
            this.showContextPicker = false;
            this.store.say(`Switched to "${this.spaceName('')}". Only this context is shared.`);
          })
        }, (sp: JsonMap) => `${idOf(sp)}`)
      }
      .width('100%')
    }
    .width('100%')
    .backgroundColor(AppColors.SURFACE)
    .borderRadius({ topLeft: AppSizes.SHEET_RADIUS, topRight: AppSizes.SHEET_RADIUS })
    .position({ x: 0, y: '40%' })
    .height('60%')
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
