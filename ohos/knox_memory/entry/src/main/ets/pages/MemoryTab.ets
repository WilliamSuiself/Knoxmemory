import { AppStore } from '../viewmodel/AppStore';
import { AppColors } from '../common/AppTheme';
import { idOf, JsonMap, KnoxException, PetMood, textOf } from '../model/Types';

@Component
export struct MemoryTab {
  @State sub: number = 0;

  build() {
    Column() {
      Tabs({ index: this.sub }) {
        TabContent() { MemoriesSubTab() }.tabBar('Memories')
        TabContent() { ConflictsSubTab() }.tabBar('Conflicts')
        TabContent() { RemindersSubTab() }.tabBar('Reminders')
      }
      .barMode(BarMode.Fixed)
      .onChange((i: number) => this.sub = i)
      .layoutWeight(1)
    }
    .width('100%').height('100%')
  }
}

@Component
struct MemoriesSubTab {
  private store: AppStore = AppStore.getInstance();
  @State tick: number = 0;
  @State items: JsonMap[] = [];
  @State authors: Map<number, string> = new Map();
  @State scope: number | null = null;
  @State query: string = '';
  @State loading: boolean = false;
  private unsubscribe: (() => void) | null = null;
  private inited = false;
  private lastSyncTick: number = 0;

  aboutToAppear(): void {
    this.lastSyncTick = this.store.syncTick;
    this.unsubscribe = this.store.subscribe(() => {
      this.tick++;
      // Mirror Flutter's ref.listen(tickProvider): quietly refresh when the
      // periodic cross-device sync bumped the tick.
      if (this.inited && this.store.syncTick !== this.lastSyncTick) {
        this.lastSyncTick = this.store.syncTick;
        this.load(true);
      }
    });
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
  }

  private async load(quiet: boolean = false): Promise<void> {
    const client = this.store.client;
    if (!client) return;
    if (!quiet) this.loading = true;
    try {
      this.items = await client.memories(this.scope);
      const authors = new Map<number, string>();
      if (this.scope != null) {
        const d = await client.space(this.scope);
        const members = d['members'];
        if (Array.isArray(members)) {
          for (const m of members as JsonMap[]) {
            const uid = m['user_id'];
            if (typeof uid === 'number') authors.set(uid, `${m['username']}`);
          }
        }
      }
      this.authors = authors;
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: e instanceof KnoxException ? e.message : `${e}`, duration: 2500 });
    } finally {
      if (!quiet) this.loading = false;
    }
  }

  private async forget(m: JsonMap): Promise<void> {
    try {
      await this.store.client!.forget(m['id'] as string | number, this.scope);
      this.items = this.items.filter(x => x !== m);
      this.store.flash(PetMood.Noting, 'Okay, it is forgotten.', 2);
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: e instanceof KnoxException ? e.message : `${e}`, duration: 2500 });
    }
  }

  build() {
    Column() {
      // Invisible node whose key reads `tick` so this component re-renders on every
      // store.subscribe() emit, without remounting (and resetting) the real content below.
      Text('').width(0).height(0).opacity(this.tick >= 0 ? 0 : 0)
      Scroll() {
        Row({ space: 8 }) {
          Text('🔒 Private')
            .fontSize(12)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(this.scope == null ? AppColors.ACCENT : AppColors.SURFACE)
            .fontColor(this.scope == null ? Color.White : AppColors.TEXT_SECONDARY)
            .borderRadius(14)
            .onClick(() => { this.scope = null; this.load(); })
          ForEach(this.store.spaces, (sp: JsonMap) => {
            Text(`👪 ${sp['name']}`)
              .fontSize(12)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .backgroundColor(this.scope === idOf(sp) ? AppColors.ACCENT : AppColors.SURFACE)
              .fontColor(this.scope === idOf(sp) ? Color.White : AppColors.TEXT_SECONDARY)
              .borderRadius(14)
              .onClick(() => { this.scope = idOf(sp); this.load(); })
          }, (sp: JsonMap) => `${idOf(sp)}`)
        }.padding({ left: 12, right: 12, top: 8 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      Row() {
        TextInput({ placeholder: 'Filter memories...', text: this.query })
          .layoutWeight(1)
          .backgroundColor(AppColors.SURFACE)
          .borderRadius(18)
          .onChange((v: string) => this.query = v)
        Text('⟳').fontSize(18).padding(10).onClick(() => this.load())
      }.width('100%').padding(12)

      if (this.loading) LoadingBar()

      List() {
        ForEach(this.shown(), (m: JsonMap) => {
          ListItem() {
            Row() {
              Text(this.scope == null ? '🔒' : '👪').fontSize(16)
              Column() {
                Text(textOf(m)).fontSize(14).fontColor(AppColors.TEXT_PRIMARY)
                Text(this.subtitle(m)).fontSize(11).fontColor(AppColors.TEXT_MUTED).margin({ top: 2 })
              }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({ left: 10 })
              Text('🗑').fontSize(16).fontColor(AppColors.TEXT_MUTED).onClick(() => this.forget(m))
            }
            .width('100%')
            .padding(12)
            .backgroundColor(AppColors.SURFACE)
            .borderRadius(12)
          }
          .margin({ left: 12, right: 12, top: 4, bottom: 4 })
        }, (m: JsonMap) => `${idOf(m)}`)

        if (this.shown().length === 0 && !this.loading) {
          ListItem() { Text('Nothing remembered here yet').fontSize(13).fontColor(AppColors.TEXT_MUTED).padding(32) }
        }
      }
      .layoutWeight(1)
    }
    .width('100%').height('100%')
    .onAppear(() => {
      if (!this.inited) {
        this.inited = true;
        this.scope = this.store.settings.spaceId;
        this.load();
      }
    })
  }

  private subtitle(m: JsonMap): string {
    const parts: string[] = [];
    const author = this.authors.get(m['author_id'] as number);
    if (author) parts.push(`by ${author}`);
    if (m['category']) parts.push(`${m['category']}`);
    if (m['valid_from']) parts.push(`${m['valid_from']}`.split('T')[0]);
    return parts.join(' · ');
  }

  private shown(): JsonMap[] {
    const q = this.query.trim().toLowerCase();
    return q.length === 0 ? this.items : this.items.filter(m => textOf(m).toLowerCase().includes(q));
  }
}

@Component
struct ConflictsSubTab {
  private store: AppStore = AppStore.getInstance();
  @State items: JsonMap[] = [];
  @State loading: boolean = false;
  @State tick: number = 0;
  private unsubscribe: (() => void) | null = null;
  private lastSyncTick: number = 0;

  aboutToAppear(): void {
    this.lastSyncTick = this.store.syncTick;
    this.unsubscribe = this.store.subscribe(() => {
      this.tick++;
      if (this.store.syncTick !== this.lastSyncTick) {
        this.lastSyncTick = this.store.syncTick;
        this.reload(true);
      }
    });
    this.reload();
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
  }

  private async reload(quiet: boolean = false): Promise<void> {
    const client = this.store.client;
    if (!client) return;
    if (!quiet) this.loading = true;
    try {
      const out: JsonMap[] = [];
      for (const c of await client.conflicts()) {
        c['_scope'] = 'Private';
        c['_space'] = null;
        out.push(c);
      }
      for (const sp of this.store.spaces) {
        const sid = idOf(sp);
        if (sid == null) continue;
        for (const c of await client.conflicts(sid)) {
          c['_scope'] = `${sp['name']}`;
          c['_space'] = sid;
          c['_admin'] = sp['role'] === 'admin';
          out.push(c);
        }
      }
      this.items = out;
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: e instanceof KnoxException ? e.message : `${e}`, duration: 2500 });
    } finally {
      this.loading = false;
    }
  }

  private async resolve(c: JsonMap, how: string): Promise<void> {
    try {
      await this.store.client!.resolveConflict(c['id'] as string | number, how, c['_space'] as number | null);
      this.store.flash(PetMood.Checking, 'Done, updated as you decided.', 2);
      this.reload();
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: e instanceof KnoxException ? e.message : `${e}`, duration: 2500 });
    }
  }

  private side(c: JsonMap, key: string): JsonMap {
    const v = c[key];
    return v !== null && typeof v === 'object' ? (v as JsonMap) : {};
  }

  build() {
    Column() {
      if (this.loading) LoadingBar()
      if (this.items.length === 0 && !this.loading) {
        Text('No contradicting memories 🎉').fontSize(14).fontColor(AppColors.TEXT_MUTED).margin({ top: 100 })
      }
      List() {
        ForEach(this.items, (c: JsonMap) => {
          ListItem() {
            Column({ space: 6 }) {
              Text(`${c['_scope']}: these two statements seem to disagree`).fontSize(13).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY)
              Text(`Earlier: ${textOf(this.side(c, 'older'))}`).fontSize(12).fontColor(AppColors.TEXT_SECONDARY)
              Text(`Later:   ${textOf(this.side(c, 'newer'))}`).fontSize(12).fontColor(AppColors.TEXT_SECONDARY)
              if (c['_space'] != null && c['_admin'] !== true) {
                Text('Only a space admin can settle this.').fontSize(12).fontColor(AppColors.TEXT_MUTED).fontStyle(FontStyle.Italic)
              } else {
                Row({ space: 8 }) {
                  Button('Later one wins').backgroundColor(AppColors.ACCENT).fontColor(Color.White).fontSize(12)
                    .onClick(() => this.resolve(c, 'supersede'))
                  Button('Keep both').backgroundColor(AppColors.SURFACE).fontColor(AppColors.TEXT_PRIMARY).fontSize(12)
                    .onClick(() => this.resolve(c, 'keep_both'))
                }
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(14)
            .backgroundColor(AppColors.SURFACE)
            .borderRadius(12)
          }
          .margin(12)
        }, (c: JsonMap) => `${idOf(c)}-${c['_space']}`)
      }
      .layoutWeight(1)
    }
    .width('100%').height('100%')
  }
}

@Component
struct RemindersSubTab {
  private store: AppStore = AppStore.getInstance();
  @State items: JsonMap[] = [];
  @State loading: boolean = false;
  @State tick: number = 0;
  private unsubscribe: (() => void) | null = null;
  private lastSyncTick: number = 0;

  aboutToAppear(): void {
    this.lastSyncTick = this.store.syncTick;
    this.unsubscribe = this.store.subscribe(() => {
      this.tick++;
      if (this.store.syncTick !== this.lastSyncTick) {
        this.lastSyncTick = this.store.syncTick;
        this.reload(true);
      }
    });
    this.reload();
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
  }

  private async reload(quiet: boolean = false): Promise<void> {
    const client = this.store.client;
    if (!client) return;
    if (!quiet) this.loading = true;
    try {
      this.items = await client.reminders();
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: e instanceof KnoxException ? e.message : `${e}`, duration: 2500 });
    } finally {
      this.loading = false;
    }
  }

  private pickDateTime(content: string): void {
    const base = new Date();
    DatePickerDialog.show({
      start: base,
      end: new Date(base.getTime() + 365 * 24 * 3600 * 1000),
      selected: base,
      onAccept: (date: DatePickerResult) => {
        const picked = new Date((date.year ?? base.getFullYear()), (date.month ?? 1) - 1, date.day ?? 1);
        TimePickerDialog.show({
          selected: base,
          useMilitaryTime: true,
          onAccept: (time: TimePickerResult) => {
            const at = new Date(picked.getFullYear(), picked.getMonth(), picked.getDate(), time.hour ?? 0, time.minute ?? 0);
            this.submit(content, at);
          },
        });
      },
    });
  }

  private async submit(content: string, at: Date): Promise<void> {
    try {
      await this.store.client!.addReminder(content, at);
      this.store.flash(PetMood.ReminderSet, `Noted! I will nudge you on ${at.toLocaleString()}.`, 4);
      this.reload();
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({ message: e instanceof KnoxException ? e.message : `${e}`, duration: 2500 });
    }
  }

  // `controller` is auto-injected by the framework (see ReminderComposerDialog's
  // `controller?: CustomDialogController` field) so it is not passed here.
  private composerController: CustomDialogController = new CustomDialogController({
    builder: ReminderComposerDialog({
      onNext: (text: string) => this.pickDateTime(text),
    }),
    alignment: DialogAlignment.Bottom,
  });

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        if (this.loading) LoadingBar()
        if (this.items.length === 0 && !this.loading) {
          Text('No reminders yet').fontSize(14).fontColor(AppColors.TEXT_MUTED).margin({ top: 100 })
        }
        List() {
          ForEach(this.items, (r: JsonMap) => {
            ListItem() {
              Row() {
                Text('⏰').fontSize(16)
                Column() {
                  Text(textOf(r)).fontSize(14).fontColor(AppColors.TEXT_PRIMARY)
                  Text(`${r['status'] ?? ''} ${r['due_at'] ?? ''}`).fontSize(11).fontColor(AppColors.TEXT_MUTED)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({ left: 10 })
                Text('✕').fontSize(14).fontColor(AppColors.TEXT_MUTED)
                  .onClick(async () => { await this.store.client!.cancelReminder(r['id'] as string | number); this.reload(); })
              }
              .width('100%').padding(12).backgroundColor(AppColors.SURFACE).borderRadius(12)
            }
            .margin({ left: 12, right: 12, top: 4, bottom: 4 })
          }, (r: JsonMap) => `${idOf(r)}`)
        }
        .layoutWeight(1)
      }
      .width('100%').height('100%')

      Text('+ New reminder')
        .fontSize(14)
        .fontColor(Color.White)
        .backgroundColor(AppColors.ACCENT)
        .padding({ left: 18, right: 18, top: 12, bottom: 12 })
        .borderRadius(24)
        .margin(16)
        .onClick(() => this.composerController.open())
    }
    .width('100%').height('100%')
  }
}

/** Text composer shown before the date/time pickers, mirroring the Dart
 *  flow: showDialog(text) -> showDatePicker -> showTimePicker -> addReminder. */
@CustomDialog
struct ReminderComposerDialog {
  controller?: CustomDialogController;
  onNext: (text: string) => void = () => {};
  @State text: string = '';

  build() {
    Column() {
      Text('Ask Bern to remind you...').fontSize(16).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).margin({ top: 20 })
      TextInput({ placeholder: 'e.g. Call Mom', text: this.text })
        .width('86%').margin({ top: 16 })
        .onChange((v: string) => this.text = v)
      Row({ space: 12 }) {
        Button('Cancel').backgroundColor(AppColors.SURFACE).fontColor(AppColors.TEXT_SECONDARY)
          .onClick(() => this.controller?.close())
        Button('Next').backgroundColor(AppColors.ACCENT).fontColor(Color.White)
          .onClick(() => {
            const t = this.text.trim();
            this.text = '';
            this.controller?.close();
            if (t.length > 0) this.onNext(t);
          })
      }.margin({ top: 16, bottom: 20 })
    }
    .width('100%')
  }
}

@Component
struct LoadingBar {
  build() {
    Progress({ value: 0, total: 100, type: ProgressType.Linear }).width('100%').height(2)
  }
}
