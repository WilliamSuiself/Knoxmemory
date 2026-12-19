import { KeyboardAvoidMode } from '@kit.ArkUI';
import { AppStore } from '../viewmodel/AppStore';
import { AppColors } from '../common/AppTheme';
import { HomeTab } from './HomeTab';
import { MemoryTab } from './MemoryTab';
import { FamilyTab } from './FamilyTab';

@Entry
@Component
struct Index {
  private store: AppStore = AppStore.getInstance();
  @State hasKey: boolean = false;
  @State activeTab: number = 0;
  @State keyInput: string = '';
  private unsubscribe: (() => void) | null = null;

  aboutToAppear(): void {
    // Default keyboard avoidance is OFFSET, which slides the whole page up and
    // pushes the chat under the status bar leaving a blank gap. RESIZE shrinks
    // the window instead, so the input bar sits on top of the keyboard and the
    // chat list simply compresses.
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    this.unsubscribe = this.store.subscribe(() => {
      this.hasKey = this.store.settings.apiKey.length > 0;
    });
    this.store.init().then(() => {
      this.hasKey = this.store.settings.apiKey.length > 0;
    });
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
  }

  build() {
    Column() {
      if (!this.hasKey) {
        this.KeyGate()
      } else {
        this.Shell()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.BACKGROUND)
  }

  @Builder Shell() {
    Tabs({ index: this.activeTab }) {
      TabContent() { HomeTab() }
        .tabBar(this.tabBarItem('Bern', '🐾', 0))
      TabContent() { MemoryTab() }
        .tabBar(this.tabBarItem('Memory', '🧠', 1))
      TabContent() { FamilyTab() }
        .tabBar(this.tabBarItem('Family', '👪', 2))
    }
    .barPosition(BarPosition.End)
    .onChange((i: number) => { this.activeTab = i; this.store.syncNow(); })
    .width('100%')
    .layoutWeight(1)
  }

  @Builder tabBarItem(label: string, icon: string, index: number) {
    Column() {
      Text(icon).fontSize(20)
      Text(label).fontSize(11).margin({ top: 2 }).fontColor(this.activeTab === index ? AppColors.ACCENT : AppColors.TEXT_MUTED)
    }.padding({ top: 6, bottom: 6 })
  }

  @Builder KeyGate() {
    Column() {
      Blank().layoutWeight(1)
      Image($rawfile('pet/standing/10.png')).width(180).height(180).objectFit(ImageFit.Contain)
      Text('Meet Bern').fontSize(24).fontWeight(FontWeight.Bold).fontColor(AppColors.TEXT_PRIMARY).margin({ top: 12 })
      Text("Enter your Knox API key so Bern can start remembering everything for your family.")
        .fontSize(14).fontColor(AppColors.TEXT_SECONDARY).textAlign(TextAlign.Center)
        .margin({ top: 8, left: 24, right: 24 })
      TextInput({ placeholder: 'Knox API Key (sk-...)', text: this.keyInput })
        .type(InputType.Password)
        .width('86%')
        .margin({ top: 20 })
        .onChange((v: string) => this.keyInput = v)
      Button('Start')
        .width('86%')
        .margin({ top: 12 })
        .backgroundColor(AppColors.ACCENT)
        .fontColor(Color.White)
        .onClick(() => this.store.setKey(this.keyInput))
      Blank().layoutWeight(2)
    }
    .width('100%')
    .height('100%')
  }
}
