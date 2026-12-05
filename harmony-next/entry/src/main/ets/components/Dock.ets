import { C, TextStyles } from '../common/Theme';
import { AppIcon } from '../common/Icons';

class DockEntry {
  label: string = '';
  icon: string = '';

  constructor(label: string, icon: string) {
    this.label = label;
    this.icon = icon;
  }
}

/**
 * Bottom navigation modelled after the HarmonyOS system tab bar:
 * a wide frosted capsule, four destinations with icon-over-label, and a
 * raised circular scan action in the middle. The pages themselves are
 * swipeable (see Index.ets), so the bar is intentionally free of a heavy
 * active pill.
 */
@Component
export struct BottomDock {
  @Prop active: number = 0;
  @Prop isDark: boolean = false;
  onSelect: (index: number) => void = () => {
  };
  onScan: () => void = () => {
  };

  private entries: DockEntry[] = [
    new DockEntry('设备', 'devices'),
    new DockEntry('快启', 'bolt'),
    new DockEntry('连接', 'link'),
    new DockEntry('我的', 'user')
  ];

  private accent(): string {
    return this.isDark ? C.brandLight : C.brand;
  }

  @Builder
  dockItem(entry: DockEntry, index: number) {
    Column({ space: 3 }) {
      AppIcon({
        name: entry.icon,
        iconSize: 22,
        color: this.active === index ? this.accent() : C.text3(this.isDark),
        strokeWidth: this.active === index ? 2.1 : 1.8
      })
      Text(entry.label)
        .fontSize(TextStyles.tiny)
        .fontWeight(this.active === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.active === index ? this.accent() : C.text3(this.isDark))
    }
    .layoutWeight(1)
    .height(56)
    .justifyContent(FlexAlign.Center)
    .onClick(() => this.onSelect(index))
  }

  @Builder
  scanAction() {
    Stack() {
      AppIcon({ name: 'scan', iconSize: 25, color: Color.White, strokeWidth: 2.1 })
    }
    .width(56)
    .height(56)
    .borderRadius(28)
    .border({ width: 2, color: this.isDark ? '#1C1C1E' : '#FFFFFF' })
    .linearGradient({
      angle: 135,
      colors: [[C.brandLight, 0.0], [C.brand, 1.0]]
    })
    .shadow({
      radius: 16,
      color: this.isDark ? '#800A59F7' : '#4D0A59F7',
      offsetX: 0,
      offsetY: 6
    })
    .offset({ y: -14 })
    .onClick(() => this.onScan())
  }

  build() {
    Row() {
      Row() {
        this.dockItem(this.entries[0], 0)
        this.dockItem(this.entries[1], 1)
        this.scanAction()
        this.dockItem(this.entries[2], 2)
        this.dockItem(this.entries[3], 3)
      }
      .width('100%')
      .height(64)
      .padding({ left: 8, right: 8 })
      .borderRadius(32)
      .backgroundColor(C.glass(this.isDark))
      .backdropBlur(26)
      .border({ width: 0.6, color: C.glassStroke(this.isDark) })
      .shadow({
        radius: 26,
        color: C.glassShadow(this.isDark),
        offsetX: 0,
        offsetY: 10
      })
    }
    .width('100%')
    .padding({ left: 16, right: 16 })
  }
}
