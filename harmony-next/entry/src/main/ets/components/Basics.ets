import { C, TextStyles } from '../common/Theme';
import { AppIcon } from '../common/Icons';
import { T } from '../common/I18n';

@Component
export struct Avatar {
  @Prop label: string = 'O';
  @Prop avatarSize: number = 44;
  @Prop from: ResourceColor = C.brand;
  @Prop to: ResourceColor = C.brandLight;
  @Prop fg: ResourceColor = Color.White;
  @Prop ring: boolean = false;
  // Draws the standard account glyph instead of a letter. Used for the
  // signed-in profile so the header reads as an avatar, not a close button.
  @Prop useIcon: boolean = false;

  build() {
    Stack() {
      if (this.useIcon) {
        AppIcon({
          name: 'user',
          iconSize: this.avatarSize * 0.46,
          color: this.fg,
          strokeWidth: 1.9
        })
      } else {
        Text(this.label)
          .fontSize(this.avatarSize * 0.38)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.fg)
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .borderRadius(this.avatarSize / 2)
    .backgroundColor(this.from)
    .border(this.ring ? { width: 2, color: '#33FFFFFF' } : { width: 0, color: Color.Transparent })
  }
}

@Component
export struct SectionHeader {
  @Prop title: string = '';
  @Prop action: string = '';
  @Prop isDark: boolean = false;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  private trf(key: string, a: string, b: string = '', c: string = ''): string {
    return T.fl(key, this.lang, a, b, c);
  }
  onAction: () => void = () => {
  };

  build() {
    Row() {
      Text(this.tr(this.title))
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.text(this.isDark))
      Blank()
      if (this.action.length > 0) {
        Row({ space: 2 }) {
          Text(this.tr(this.action))
            .fontSize(TextStyles.body2)
            .fontColor(C.brand)
          AppIcon({ name: 'chevronRight', iconSize: 14, color: C.brand, strokeWidth: 2 })
        }
        .padding({ left: 8, right: 2, top: 4, bottom: 4 })
        .onClick(() => this.onAction())
      }
    }
    .width('100%')
    .height(28)
    .margin({ bottom: 8 })
  }
}

@Component
export struct Pill {
  @Prop text: string = '';
  @Prop fg: ResourceColor = C.brand;
  @Prop bg: ResourceColor = '#EAF1FE';
  @Prop icon: string = '';
  @Prop dot: boolean = false;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  private trf(key: string, a: string, b: string = '', c: string = ''): string {
    return T.fl(key, this.lang, a, b, c);
  }

  build() {
    Row({ space: 4 }) {
      if (this.dot) {
        Circle()
          .width(6)
          .height(6)
          .fill(this.fg)
      }
      if (this.icon.length > 0) {
        AppIcon({ name: this.icon, iconSize: 11, color: this.fg, strokeWidth: 2 })
      }
      Text(this.tr(this.text))
        .fontSize(TextStyles.tiny)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.fg)
    }
    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
    .borderRadius(6)
    .backgroundColor(this.bg)
  }
}

@Component
export struct IconButton {
  @Prop icon: string = 'more';
  @Prop buttonSize: number = 40;
  @Prop iconSize: number = 20;
  @Prop fg: ResourceColor = '#182431';
  @Prop bg: ResourceColor = '#00000000';
  @Prop strokeWidth: number = 1.8;
  onTap: () => void = () => {
  };

  build() {
    Stack() {
      AppIcon({ name: this.icon, iconSize: this.iconSize, color: this.fg, strokeWidth: this.strokeWidth })
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
    .borderRadius(this.buttonSize / 2)
    .backgroundColor(this.bg)
    .onClick(() => this.onTap())
  }
}

@Component
export struct GradientButton {
  @Prop label: string = '';
  @Prop icon: string = '';
  @Prop from: ResourceColor = C.brand;
  @Prop to: ResourceColor = C.brand;
  @Prop buttonHeight: number = 48;
  @Prop isEnabled: boolean = true;
  @Prop loading: boolean = false;
  @Prop isDark: boolean = false;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  private trf(key: string, a: string, b: string = '', c: string = ''): string {
    return T.fl(key, this.lang, a, b, c);
  }
  onTap: () => void = () => {
  };

  build() {
    Row({ space: 6 }) {
      if (this.loading) {
        LoadingProgress()
          .width(20)
          .height(20)
          .color(Color.White)
      } else if (this.icon.length > 0) {
        AppIcon({ name: this.icon, iconSize: 19, color: Color.White, strokeWidth: 2 })
      }
      Text(this.tr(this.loading ? '请稍候' : this.label))
        .fontSize(TextStyles.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isEnabled && !this.loading ? Color.White : C.text3(this.isDark))
    }
    .justifyContent(FlexAlign.Center)
    .width('100%')
    .height(this.buttonHeight)
    .borderRadius(this.buttonHeight / 2)
    .backgroundColor(this.isEnabled && !this.loading
      ? this.from
      : (this.isDark ? '#2C2C2E' : '#E8EAED'))
    .onClick(() => {
      if (this.isEnabled && !this.loading) {
        this.onTap();
      }
    })
  }
}

@Component
export struct EmptyState {
  @Prop icon: string = 'devices';
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop action: string = '';
  @Prop accent: string = '';
  @Prop isDark: boolean = false;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  private trf(key: string, a: string, b: string = '', c: string = ''): string {
    return T.fl(key, this.lang, a, b, c);
  }
  onAction: () => void = () => {
  };

  build() {
    Column({ space: 0 }) {
      Stack() {
        AppIcon({
          name: this.icon,
          iconSize: 30,
          color: this.accent.length > 0 ? this.accent : C.text3(this.isDark),
          strokeWidth: 1.5
        })
      }
      .width(64)
      .height(64)
      .borderRadius(32)
      .backgroundColor(C.fill(this.isDark))

      Text(this.tr(this.title))
        .fontSize(TextStyles.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.text(this.isDark))
        .margin({ top: 16 })

      if (this.subtitle.length > 0) {
        Text(this.tr(this.subtitle))
          .fontSize(TextStyles.body2)
          .fontColor(C.text3(this.isDark))
          .textAlign(TextAlign.Center)
          .lineHeight(21)
          .maxLines(3)
          .margin({ top: 6 })
          .padding({ left: 12, right: 12 })
      }

      if (this.action.length > 0) {
        Text(this.tr(this.action))
          .fontSize(TextStyles.body2)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.brand)
          .padding({ left: 18, right: 18, top: 9, bottom: 9 })
          .backgroundColor(C.fill(this.isDark))
          .borderRadius(C.radiusFull)
          .margin({ top: 20 })
          .onClick(() => this.onAction())
      }
    }
    .width('100%')
    .padding({ top: 48, bottom: 48 })
  }
}

@Component
export struct StatBlock {
  @Prop value: string = '';
  @Prop label: string = '';
  @Prop accent: ResourceColor = '#182431';
  @Prop isDark: boolean = false;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  private trf(key: string, a: string, b: string = '', c: string = ''): string {
    return T.fl(key, this.lang, a, b, c);
  }

  build() {
    Column({ space: 2 }) {
      Text(this.value)
        .fontSize(22)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.accent)
      Text(this.tr(this.label))
        .fontSize(TextStyles.tiny)
        .fontColor(C.text3(this.isDark))
    }
    .alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct DividerLine {
  @Prop isDark: boolean = false;
  @Prop inset: number = 0;

  build() {
    Divider()
      .strokeWidth(0.5)
      .color(C.line(this.isDark))
      .margin({ left: this.inset, right: this.inset })
  }
}

@Component
export struct ToggleRow {
  @Prop icon: string = 'settings';
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop accent: ResourceColor = C.brand;
  @Prop isOn: boolean = false;
  @Prop isDark: boolean = false;
  @Prop showDivider: boolean = true;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  private trf(key: string, a: string, b: string = '', c: string = ''): string {
    return T.fl(key, this.lang, a, b, c);
  }
  onToggle: (value: boolean) => void = () => {
  };

  build() {
    Column() {
      Row({ space: 12 }) {
        Stack() {
          AppIcon({ name: this.icon, iconSize: 18, color: C.text2(this.isDark), strokeWidth: 1.8 })
        }
        .width(32)
        .height(32)
        .borderRadius(10)
        .backgroundColor(C.fill(this.isDark))

        Column({ space: 2 }) {
          Text(this.tr(this.title))
            .fontSize(TextStyles.body)
            .fontColor(C.text(this.isDark))
          if (this.subtitle.length > 0) {
            Text(this.tr(this.subtitle))
              .fontSize(TextStyles.caption)
              .fontColor(C.text3(this.isDark))
              .maxLines(2)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.isOn })
          .selectedColor(C.brand)
          .switchPointColor(Color.White)
          .onChange((value: boolean) => this.onToggle(value))
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 11, bottom: 11 })

      if (this.showDivider) {
        Divider()
          .strokeWidth(0.5)
          .color(C.line(this.isDark))
          .margin({ left: 60, right: 16 })
      }
    }
    .width('100%')
  }
}

@Component
export struct ValueRow {
  @Prop icon: string = 'settings';
  @Prop title: string = '';
  @Prop value: string = '';
  @Prop accent: ResourceColor = C.brand;
  @Prop isDark: boolean = false;
  @Prop showDivider: boolean = true;
  @Prop danger: boolean = false;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  private trf(key: string, a: string, b: string = '', c: string = ''): string {
    return T.fl(key, this.lang, a, b, c);
  }
  onTap: () => void = () => {
  };
  build() {
    Column() {
      Row({ space: 12 }) {
        Stack() {
          AppIcon({
            name: this.icon,
            iconSize: 18,
            color: this.danger ? C.red : C.text2(this.isDark),
            strokeWidth: 1.8
          })
        }
        .width(32)
        .height(32)
        .borderRadius(10)
        .backgroundColor(this.danger ? C.redSoft(this.isDark) : C.fill(this.isDark))

        Text(this.tr(this.title))
          .fontSize(TextStyles.body)
          .fontColor(this.danger ? C.red : C.text(this.isDark))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.value.length > 0) {
          Text(this.tr(this.value))
            .fontSize(TextStyles.body2)
            .fontColor(C.text3(this.isDark))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        if (!this.danger) {
          AppIcon({ name: 'chevronRight', iconSize: 16, color: C.text4(this.isDark), strokeWidth: 2 })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 14, top: 11, bottom: 11 })
      .onClick(() => this.onTap())

      if (this.showDivider) {
        Divider()
          .strokeWidth(0.5)
          .color(C.line(this.isDark))
          .margin({ left: 60, right: 16 })
      }
    }
    .width('100%')
  }
}

@Component
export struct SliderRow {
  @Prop icon: string = 'settings';
  @Prop title: string = '';
  @Prop valueText: string = '';
  @Prop value: number = 0;
  @Prop minValue: number = 0;
  @Prop maxValue: number = 100;
  @Prop step: number = 1;
  @Prop accent: ResourceColor = C.brand;
  @Prop isDark: boolean = false;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  private trf(key: string, a: string, b: string = '', c: string = ''): string {
    return T.fl(key, this.lang, a, b, c);
  }
  onValue: (value: number) => void = () => {
  };

  build() {
    Column({ space: 6 }) {
      Row({ space: 10 }) {
        Stack() {
          AppIcon({ name: this.icon, iconSize: 17, color: C.text2(this.isDark), strokeWidth: 1.8 })
        }
        .width(32)
        .height(32)
        .borderRadius(10)
        .backgroundColor(C.fill(this.isDark))

        Text(this.tr(this.title))
          .fontSize(TextStyles.body2)
          .fontColor(C.text(this.isDark))
          .layoutWeight(1)

        Text(this.tr(this.valueText))
          .fontSize(TextStyles.body2)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.accent)
      }
      .width('100%')

      Slider({
        value: this.value,
        min: this.minValue,
        max: this.maxValue,
        step: this.step,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(this.accent)
        .blockColor(Color.White)
        .trackColor(C.fillStrong(this.isDark))
        .onChange((next: number) => this.onValue(next))
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 10 })
  }
}
