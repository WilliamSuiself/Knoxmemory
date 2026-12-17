import { AppStore } from '../viewmodel/AppStore';
import { AppColors } from '../common/AppTheme';
import { idOf, JsonMap, KnoxException, PetMood } from '../model/Types';

function slug(s: string): string {
  const base = s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
  const rnd = Math.floor(Math.random() * 0xffff).toString(16).padStart(4, '0');
  return `${base.length === 0 ? 'ctx' : base}-${rnd}`;
}

@CustomDialog
struct PromptDialog {
  controller?: CustomDialogController;
  title: string = '';
  hint: string = '';
  onOk: (text: string) => void = () => {};
  @State text: string = '';

  build() {
    Column() {
      Text(this.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).margin({ top: 20 })
      TextInput({ placeholder: this.hint, text: this.text })
        .width('86%').margin({ top: 16 })
        .onChange((v: string) => this.text = v)
      Row({ space: 12 }) {
        Button('Cancel').backgroundColor(AppColors.SURFACE).fontColor(AppColors.TEXT_SECONDARY)
          .onClick(() => this.controller?.close())
        Button('OK').backgroundColor(AppColors.ACCENT).fontColor(Color.White)
          .onClick(() => {
            const t = this.text.trim();
            this.text = '';
            this.controller?.close();
            if (t.length > 0) this.onOk(t);
          })
      }.margin({ top: 16, bottom: 20 })
    }
    .width('100%')
  }
}

@CustomDialog
struct RolePickDialog {
  controller?: CustomDialogController;
  onPick: (role: string) => void = () => {};

  build() {
    Column() {
      Text('Choose a role').fontSize(16).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).margin({ top: 20, bottom: 8 })
      this.option('writer', 'Writer: can add memories (default)')
      this.option('reader', 'Reader: can only read')
      this.option('admin', 'Admin: can manage members and settle conflicts')
    }
    .width('100%').padding({ bottom: 20 })
  }

  @Builder option(role: string, label: string) {
    Text(label)
      .width('100%')
      .fontSize(14)
      .fontColor(AppColors.TEXT_PRIMARY)
      .padding(14)
      .onClick(() => { this.controller?.close(); this.onPick(role); })
  }
}

@Component
export struct FamilyTab {
  private store: AppStore = AppStore.getInstance();
  @State tick: number = 0;
  private unsubscribe: (() => void) | null = null;

  // Dialogs must be declared as member fields (see CustomDialogController docs);
  // per-call data (which space we're inviting into, the entered username) is
  // threaded through plain fields read inside the deferred onOk/onPick closures.
  private invitingSpaceId: number = 0;
  private pendingUsername: string = '';

  // Note: `controller` is auto-injected by the framework into any @CustomDialog
  // struct that declares a `controller?: CustomDialogController` field, so it
  // is not (and cannot be, self-reference) passed explicitly here.
  private createController: CustomDialogController = new CustomDialogController({
    builder: PromptDialog({
      title: 'New context', hint: 'e.g. Our Home, Acme Corp, Project Atlas',
      onOk: (name: string) => this.onCreateContext(name),
    }),
  });

  private inviteUsernameController: CustomDialogController = new CustomDialogController({
    builder: PromptDialog({
      title: 'Invite someone', hint: 'Their Knox username',
      onOk: (username: string) => this.onUsernameEntered(username),
    }),
  });

  private roleController: CustomDialogController = new CustomDialogController({
    builder: RolePickDialog({ onPick: (role: string) => this.onRolePicked(role) }),
  });

  private nameController: CustomDialogController = new CustomDialogController({
    builder: PromptDialog({
      title: 'What should Bern call you?', hint: 'Your name',
      onOk: (name: string) => this.store.setName(name),
    }),
  });

  aboutToAppear(): void {
    this.unsubscribe = this.store.subscribe(() => this.tick++);
    this.store.refreshSpaces();
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
  }

  private toast(s: string): void {
    this.getUIContext().getPromptAction().showToast({ message: s, duration: 2500 });
  }

  private create(): void {
    this.createController.open();
  }

  private async onCreateContext(name: string): Promise<void> {
    try {
      const s = await this.store.client!.createSpace(name, slug(name));
      const id = idOf(s);
      if (id != null) await this.store.setSpace(id);
      await this.store.refreshSpaces();
      this.store.flash(PetMood.ReminderSet, `"${name}" is ready! Invite people to join.`, 4);
    } catch (e) {
      this.toast(e instanceof KnoxException ? e.message : `${e}`);
    }
  }

  private invite(spaceId: number): void {
    this.invitingSpaceId = spaceId;
    this.inviteUsernameController.open();
  }

  private onUsernameEntered(username: string): void {
    this.pendingUsername = username;
    this.roleController.open();
  }

  private async onRolePicked(role: string): Promise<void> {
    const spaceId = this.invitingSpaceId;
    const username = this.pendingUsername;
    try {
      await this.store.client!.addMember(spaceId, username, role);
      await this.store.membersOf(spaceId);
      this.store.flash(PetMood.Notified, `${username} joined as ${role}! Woof!`, 4);
    } catch (e) {
      this.toast(e instanceof KnoxException ? e.message : `${e}`);
    }
  }

  private setName(): void {
    this.nameController.open();
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      // Invisible node whose key reads `tick` so this component re-renders on every
      // store.subscribe() emit, without remounting (and resetting) the real content below.
      Text('').width(0).height(0).opacity(this.tick >= 0 ? 0 : 0)
      Scroll() {
        Column({ space: 4 }) {
          Row() {
            Text('🪪').fontSize(18)
            Column() {
              Text('You are').fontSize(12).fontColor(AppColors.TEXT_MUTED)
              Text(this.store.settings.name.length === 0 ? 'Tap to set your name' : this.store.settings.name)
                .fontSize(14).fontColor(AppColors.TEXT_PRIMARY)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({ left: 10 })
            Text('✎').fontSize(14).fontColor(AppColors.TEXT_SECONDARY)
          }
          .width('100%').padding(14).backgroundColor(AppColors.SURFACE).borderRadius(12).margin({ bottom: 12 })
          .onClick(() => this.setName())

          Text('Contexts').fontSize(17).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).alignSelf(ItemAlign.Start)
          Text('A context is a shared memory space: Family, a company, a project team. Bern only reads the active context plus your own private memory, so nothing leaks between them. Everything written to a context is tagged with who said it.')
            .fontSize(12).fontColor(AppColors.TEXT_SECONDARY).margin({ top: 4, bottom: 8 })

          Row() {
            Text('🔒').fontSize(16)
            Column() {
              Text('Private memory only').fontSize(14).fontColor(AppColors.TEXT_PRIMARY)
              Text('Personal facts: only you can see them').fontSize(11).fontColor(AppColors.TEXT_MUTED)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({ left: 10 })
            Radio({ value: 'private', group: 'space' }).checked(this.store.settings.spaceId == null)
              .onChange((checked: boolean) => { if (checked) this.store.setSpace(null); })
          }
          .width('100%').padding(14).backgroundColor(AppColors.SURFACE).borderRadius(12).margin({ bottom: 8 })

          if (this.store.spaces.length === 0) {
            Text('No contexts yet. Tap "New context".').fontSize(13).fontColor(AppColors.TEXT_MUTED).margin({ top: 24 })
          }

          ForEach(this.store.spaces, (sp: JsonMap) => SpaceCard({ space: sp, onInvite: (id: number) => this.invite(id) }), (sp: JsonMap) => `${idOf(sp)}`)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 12, bottom: 100 })
      }
      .width('100%').height('100%')

      Text('+ New context')
        .fontSize(14).fontColor(Color.White)
        .backgroundColor(AppColors.ACCENT)
        .padding({ left: 18, right: 18, top: 12, bottom: 12 })
        .borderRadius(24)
        .margin(16)
        .onClick(() => this.create())
    }
    .width('100%').height('100%')
  }
}

@Component
struct SpaceCard {
  private store: AppStore = AppStore.getInstance();
  space: JsonMap = {};
  onInvite: (id: number) => void = () => {};
  @State members: JsonMap[] = [];
  @State loading: boolean = false;

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    const id = idOf(this.space);
    if (id == null) return;
    this.loading = true;
    try {
      this.members = await this.store.membersOf(id);
    } finally {
      this.loading = false;
    }
  }

  private async removeMember(userId: number): Promise<void> {
    const id = idOf(this.space);
    if (id == null) return;
    await this.store.client!.removeMember(id, userId);
    this.load();
  }

  build() {
    Column() {
      Row() {
        Text('👪').fontSize(16)
        Column() {
          Text(`${this.space['name']}`).fontSize(14).fontColor(AppColors.TEXT_PRIMARY)
          Text(`My role: ${this.space['role'] ?? '-'}`).fontSize(11).fontColor(AppColors.TEXT_MUTED)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1).margin({ left: 10 })
        Radio({ value: `${idOf(this.space)}`, group: 'space' }).checked(this.store.settings.spaceId === idOf(this.space))
          .onChange((checked: boolean) => { if (checked) this.store.setSpace(idOf(this.space)); })
      }.width('100%')

      if (this.loading) Progress({ value: 0, total: 100, type: ProgressType.Linear }).width('100%').height(2).margin({ top: 8 })

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.members, (m: JsonMap) => {
          Row() {
            Text('👤').fontSize(12)
            Text(`${m['username'] ?? m['user_id']} · ${m['role']}`).fontSize(11).fontColor(AppColors.TEXT_PRIMARY).margin({ left: 4 })
            if (this.space['role'] === 'admin' && m['user_id'] !== this.space['owner_id']) {
              Text(' ✕').fontSize(11).fontColor(AppColors.DANGER).onClick(() => this.removeMember(m['user_id'] as number))
            }
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(AppColors.BACKGROUND)
          .borderRadius(10)
          .margin({ right: 6, top: 6 })
        }, (m: JsonMap) => `${m['user_id']}`)
      }.margin({ top: 6 })

      if (this.space['role'] === 'admin') {
        Text('Invite')
          .fontSize(12).fontColor(AppColors.ACCENT)
          .alignSelf(ItemAlign.End).margin({ top: 8 })
          .onClick(() => { const id = idOf(this.space); if (id != null) this.onInvite(id); })
      }
    }
    .width('100%').padding(14).backgroundColor(AppColors.SURFACE).borderRadius(12).margin({ bottom: 10 })
  }
}
