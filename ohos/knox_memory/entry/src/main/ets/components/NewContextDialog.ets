/**
 * Typed context creation dialog, mirroring lib/screens/new_context.dart:
 * pick a type (family / work / project / brainstorm), enter a name, create.
 * The project_id encodes the type prefix via newProjectId().
 */
import { AppColors } from '../common/AppTheme';
import { CTX_INFOS, CtxInfo, CtxType, newProjectId } from '../model/Contexts';
import { idOf, KnoxException, PetMood } from '../model/Types';
import { AppStore } from '../viewmodel/AppStore';

/** Shared creation logic used by both HomeTab and FamilyTab. */
export async function createContext(store: AppStore, type: CtxType, name: string): Promise<void> {
  const s = await store.client!.createSpace(name, newProjectId(type, name));
  const id = idOf(s);
  await store.refreshSpaces();
  if (id != null) await store.setSpace(id);
  store.flash(PetMood.ReminderSet, `"${name}" is ready! Invite people from the Family tab.`, 4);
}

@CustomDialog
export struct NewContextDialog {
  controller?: CustomDialogController;
  onError: (msg: string) => void = () => {};
  @State type: CtxType = CtxType.Family;
  @State name: string = '';
  private store: AppStore = AppStore.getInstance();

  build() {
    Column() {
      Text('New context').fontSize(16).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY)
        .alignSelf(ItemAlign.Start).margin({ top: 20, left: 20 })

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(CTX_INFOS, (info: CtxInfo) => {
          Row() {
            Text(info.icon).fontSize(13)
            Text(info.label).fontSize(12).margin({ left: 4 })
              .fontColor(this.type === info.type ? Color.White : AppColors.TEXT_PRIMARY)
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(this.type === info.type ? info.color : AppColors.BACKGROUND)
          .borderRadius(14)
          .margin({ right: 8, top: 8 })
          .onClick(() => this.type = info.type)
        }, (info: CtxInfo) => info.type)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 4 })

      TextInput({ placeholder: this.hintOf(), text: this.name })
        .width('86%').margin({ top: 16 })
        .onChange((v: string) => this.name = v)

      Row({ space: 12 }) {
        Button('Cancel').backgroundColor(AppColors.SURFACE).fontColor(AppColors.TEXT_SECONDARY)
          .onClick(() => this.controller?.close())
        Button('Create').backgroundColor(AppColors.ACCENT).fontColor(Color.White)
          .onClick(async () => {
            const n = this.name.trim();
            this.name = '';
            this.controller?.close();
            if (n.length === 0) return;
            try {
              await createContext(this.store, this.type, n);
            } catch (e) {
              this.onError(e instanceof KnoxException ? e.message : `${e}`);
            }
          })
      }.margin({ top: 16, bottom: 20 })
    }
    .width('100%')
  }

  private hintOf(): string {
    for (const i of CTX_INFOS) {
      if (i.type === this.type) return i.hint;
    }
    return 'Context name';
  }
}
