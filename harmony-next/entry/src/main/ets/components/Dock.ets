import { curves } from '@kit.ArkUI';
import { C, TextStyles } from '../common/Theme';
import { AppIcon } from '../common/Icons';
import { Layout } from '../common/Layout';
import { T } from '../common/I18n';

class DockEntry {
  label: string = '';
  icon: string = '';

  constructor(label: string, icon: string) {
    this.label = label;
    this.icon = icon;
  }
}

/**
 * Floating bottom navigation built as one piece of liquid glass.
 *
 * The material is modelled after Kyant's "Backdrop" liquid-glass library
 * (https://github.com/Kyant0/AndroidLiquidGlass): a blurred, vibrancy-boosted
 * backdrop, an SDF-style lens bevel that bends light along the rounded edge,
 * a directional specular highlight (light comes from the upper-left) and a
 * dark inner lip that gives the slab physical thickness. ArkUI has no runtime
 * shader access, so the lens is approximated with narrow edge gradients and a
 * radial light bloom instead of sampling displaced backdrop pixels.
 *
 * The selection capsule is damped and stretches between tabs while dragging,
 * the same behaviour as the library's LiquidBottomTabs.
 *
 * `glassLevel` (0 off / 1 smooth / 2 balanced / 3 ultra) tunes fidelity.
 */
@Component
export struct BottomDock {
  @Prop active: number = 0;
  @Prop isDark: boolean = false;
  @Prop vpWidth: number = 360;
  @StorageLink('glassLevel') glassLevel: number = 2;
  @StorageLink('lang') lang: string = 'zh-Hans';

  private tr(key: string): string {
    return T.tl(key, this.lang);
  }

  onSelect: (index: number) => void = () => {
  };

  @State private dockWidth: number = 0;
  @State private dragFraction: number = -1;
  @State private pressed: boolean = false;
  @State private touchX: number = 0;
  @State private highlightOn: boolean = false;

  private dragStart: number = 0;

  /** Hit-test helper: maps a local x coordinate (vp) to a tab index. */
  private indexAt(x: number): number {
    const width = this.itemWidth();
    if (width <= 0) {
      return this.active;
    }
    const raw = Math.floor((x - 6) / width);
    if (raw < 0) {
      return 0;
    }
    if (raw > 3) {
      return 3;
    }
    return raw;
  }

  private entries: DockEntry[] = [
    new DockEntry('设备', 'devices'),
    new DockEntry('快启', 'bolt'),
    new DockEntry('连接', 'link'),
    new DockEntry('我的', 'user')
  ];

  // ---- Geometry ------------------------------------------------------------

  private itemWidth(): number {
    const inner = this.dockWidth - 12;
    if (inner <= 0) {
      return 0;
    }
    return inner / 4;
  }

  private capsuleBaseWidth(): number {
    const width = this.itemWidth();
    if (width <= 0) {
      return 62;
    }
    return Math.max(56, Math.min(72, width * 0.82));
  }

  /** Continuous tab position: follows the finger while dragging. */
  private fraction(): number {
    return this.dragFraction >= 0 ? this.dragFraction : this.active;
  }

  /** Distance from the nearest tab centre, 0..0.5. */
  private stretch(): number {
    if (this.dragFraction < 0) {
      return 0;
    }
    return Math.abs(this.fraction() - Math.round(this.fraction()));
  }

  private capsuleWidth(): number {
    return this.capsuleBaseWidth() + this.stretch() * 16;
  }

  private capsuleHeight(): number {
    return 40 - this.stretch() * 4;
  }

  private capsuleOffset(): number {
    const width = this.itemWidth();
    if (width <= 0) {
      return 0;
    }
    return 6 + this.fraction() * width + (width - this.capsuleWidth()) / 2;
  }

  // ---- Material tokens -----------------------------------------------------

  private accent(): string {
    return this.isDark ? '#A9C7FF' : C.brand;
  }

  private bodyTint(): string {
    if (this.glassLevel <= 0) {
      return this.isDark ? '#F20D0E12' : '#F2F7F9FC';
    }
    // Dark mode stays genuinely translucent so page content reads through the
    // glass; a light smoked wash is enough to keep labels legible.
    return this.isDark ? '#380A0C12' : '#9EFFFFFF';
  }

  private rimStrong(): string {
    return this.isDark ? '#9EFFFFFF' : '#FFFFFF';
  }

  private rimSoft(): string {
    return this.isDark ? '#38FFFFFF' : '#8CFFFFFF';
  }

  private hairline(): string {
    return this.isDark ? '#1FFFFFFF' : '#17101828';
  }

  private shadowColor(): string {
    return this.isDark ? '#A6000000' : '#24101828';
  }

  private blurRadius(): number {
    if (this.glassLevel >= 3) {
      return 72;
    }
    if (this.glassLevel === 2) {
      return 52;
    }
    if (this.glassLevel === 1) {
      return 26;
    }
    return 0;
  }

  private blurSaturation(): number {
    if (this.glassLevel >= 3) {
      return 2.4;
    }
    if (this.glassLevel === 2) {
      return 2.1;
    }
    return 1.6;
  }

  private pressScale(): number {
    if (this.glassLevel <= 0) {
      return 1;
    }
    return this.pressed ? 1.012 : 1;
  }

  // ---- Backdrop layers -----------------------------------------------------

  @Builder
  solidBody() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor(this.bodyTint())
  }

  /**
   * The real backdrop: blurred and vibrancy-boosted page content. Brightness
   * is pulled down in dark mode so the material reads as smoked glass instead
   * of a grey panel.
   */
  @Builder
  vibrancyBody() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor(this.bodyTint())
      .backgroundEffect({
        radius: this.blurRadius(),
        saturation: this.blurSaturation(),
        // Keep the dark backdrop bright enough for the glass to feel clear
        // instead of collapsing into a flat black panel.
        brightness: this.isDark ? 0.96 : 1.04,
        color: '#00000000'
      })
  }

  /**
   * Lens bevel: a narrow bright band where the curved edge refracts light
   * downward, a short fade, then neutral glass, then a dark lower lip. This
   * is the ArkUI stand-in for Backdrop's SDF refraction shader.
   */
  @Builder
  lensBevel() {
    Column()
      .width('100%')
      .height('100%')
      .linearGradient({
        angle: 180,
        colors: this.isDark
          ? [['#3DFFFFFF', 0.0], ['#1AFFFFFF', 0.05], ['#00FFFFFF', 0.16],
            ['#00000000', 0.62], ['#14000000', 0.88], ['#22000000', 0.99],
            ['#4DFFFFFF', 1.0]]
          : [['#B3FFFFFF', 0.0], ['#4DFFFFFF', 0.06], ['#00FFFFFF', 0.17],
            ['#00000000', 0.62], ['#0D101828', 0.88], ['#1F101828', 0.99],
            ['#E6FFFFFF', 1.0]]
      })
      .hitTestBehavior(HitTestMode.None)
  }

  /** Upper-left corner catches the light: the lens converges there. */
  @Builder
  cornerBloom() {
    Column()
      .width('100%')
      .height('100%')
      .radialGradient({
        center: [this.dockWidth * 0.14, 10],
        radius: 150,
        colors: this.isDark
          ? [['#17FFFFFF', 0.0], ['#0AFFFFFF', 0.45], ['#00000000', 1.0]]
          : [['#8CFFFFFF', 0.0], ['#3DFFFFFF', 0.45], ['#00FFFFFF', 1.0]]
      })
      .hitTestBehavior(HitTestMode.None)
  }

  /** Curved side walls of the slab, lit from the top-left. */
  @Builder
  sideWalls() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width(26)
        .height('100%')
        .linearGradient({
          angle: 90,
          colors: this.isDark
            ? [['#1FFFFFFF', 0.0], ['#0AFFFFFF', 0.5], ['#00000000', 1.0]]
            : [['#B3FFFFFF', 0.0], ['#33FFFFFF', 0.55], ['#00FFFFFF', 1.0]]
        })
      Column()
        .width(26)
        .height('100%')
        .linearGradient({
          angle: 270,
          colors: this.isDark
            ? [['#0FFFFFFF', 0.0], ['#05000000', 0.6], ['#00000000', 1.0]]
            : [['#8CFFFFFF', 0.0], ['#1AFFFFFF', 0.6], ['#00FFFFFF', 1.0]]
        })
        .position({ x: '100%', y: 0 })
        .translate({ x: -26 })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }

  /** Pointer-following specular bloom, like Backdrop's InteractiveHighlight. */
  @Builder
  interactiveHighlight() {
    Column()
      .width('100%')
      .height('100%')
      .radialGradient({
        center: [this.touchX, 22],
        radius: 120,
        colors: this.isDark
          ? [['#1FFFFFFF', 0.0], ['#12FFFFFF', 0.35], ['#00000000', 1.0]]
          : [['#B3FFFFFF', 0.0], ['#4DFFFFFF', 0.4], ['#00FFFFFF', 1.0]]
      })
      .opacity(this.highlightOn ? 1 : 0)
      .animation({ duration: 260, curve: Curve.EaseOut })
      .hitTestBehavior(HitTestMode.None)
  }

  /** Straight top edge highlight, the brightest line in the material. */
  @Builder
  topEdge() {
    Row() {
      Row()
        .height(1)
        .width('100%')
        .linearGradient({
          angle: 90,
          colors: [
            ['#00FFFFFF', 0.0],
            [this.rimSoft(), 0.10],
            [this.rimStrong(), 0.30],
            [this.rimStrong(), 0.52],
            [this.rimSoft(), 0.78],
            ['#00FFFFFF', 1.0]
          ]
        })
    }
    .width('100%')
    .height(1)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  bottomLip() {
    Column() {
      Blank()
      Row()
        .height(0.8)
        .width('46%')
        .linearGradient({
          angle: 90,
          colors: [
            ['#00FFFFFF', 0.0],
            [this.isDark ? '#2EFFFFFF' : '#B8FFFFFF', 0.5],
            ['#00FFFFFF', 1.0]
          ]
        })
        .margin({ bottom: 1 })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }

  // ---- Selection capsule ---------------------------------------------------

  @Builder
  selectedBubble() {
    Stack({ alignContent: Alignment.Center }) {
      // Frosted pill body.
      Column()
        .width('100%')
        .height('100%')
        .borderRadius(20)
        .backgroundColor(this.isDark ? '#0FFFFFFF' : '#E8F3F6FA')
        .border({ width: 0.8, color: this.isDark ? '#2EFFFFFF' : '#FFFFFF' })
        .shadow({
          radius: this.glassLevel >= 3 ? 10 : 8,
          color: this.isDark ? '#38000000' : '#26121A2E',
          offsetX: 0,
          offsetY: 2
        })

      // Cool refraction trapped inside the pill.
      Column()
        .width('100%')
        .height('100%')
        .borderRadius(20)
        .linearGradient({
          angle: 132,
          colors: this.isDark
            ? [['#244C8DFF', 0.0], ['#00000000', 0.58]]
            : [['#140A59F7', 0.0], ['#00000000', 0.62]]
        })

      // Lens bevel on the pill: bright upper edge, dark lower lip.
      Column()
        .width('100%')
        .height('100%')
        .borderRadius(20)
        .linearGradient({
          angle: 180,
          colors: this.isDark
            ? [['#1FFFFFFF', 0.0], ['#00FFFFFF', 0.22], ['#00000000', 0.78], ['#1A000000', 1.0]]
            : [['#E6FFFFFF', 0.0], ['#00FFFFFF', 0.24], ['#00000000', 0.80], ['#14000000', 1.0]]
        })

      // Chromatic dispersion: the blue and red fringes of a thick lens.
      if (this.glassLevel >= 3) {
        Row() {
          Column()
            .width(1)
            .height('58%')
            .borderRadius(1)
            .linearGradient({
              angle: 180,
              colors: [['#0000C8FF', 0.0], ['#5900C8FF', 0.35], ['#00000000', 1.0]]
            })
          Blank()
          Column()
            .width(1)
            .height('58%')
            .borderRadius(1)
            .linearGradient({
              angle: 180,
              colors: [['#00FF5C93', 0.0], ['#3DFF5C93', 0.35], ['#00000000', 1.0]]
            })
        }
        .width('100%')
        .height('100%')
        .padding({ left: 0.5, right: 0.5 })
      }

      // Mirrored lower lip.
      Column() {
        Blank()
        Row()
          .height(0.8)
          .width('52%')
          .linearGradient({
            angle: 90,
            colors: [
              ['#00FFFFFF', 0.0],
              [this.isDark ? '#1CFFFFFF' : '#B8FFFFFF', 0.5],
              ['#00FFFFFF', 1.0]
            ]
          })
          .margin({ bottom: 2 })
      }
      .width('100%')
      .height('100%')
    }
    .width(this.capsuleWidth())
    .height(this.capsuleHeight())
    .offset({ x: this.capsuleOffset(), y: 10 + (40 - this.capsuleHeight()) / 2 })
    .scale({ x: this.pressed ? 1.02 : 1, y: this.pressed ? 1.02 : 1 })
    .animation({
      duration: this.dragFraction >= 0 ? 0 : 440,
      curve: curves.springMotion(0.36, 0.82)
    })
    .hitTestBehavior(HitTestMode.None)
  }

  // ---- Items ---------------------------------------------------------------

  @Builder
  dockItem(entry: DockEntry, index: number) {
    Column({ space: 2 }) {
      Row() {
        AppIcon({
          name: entry.icon,
          iconSize: 22,
          color: this.active === index ? this.accent() : C.text3(this.isDark),
          strokeWidth: this.active === index ? 2 : 1.7
        })
      }
      .scale({
        x: this.active === index ? 1.06 : 1,
        y: this.active === index ? 1.06 : 1
      })
      .animation({ duration: 300, curve: curves.springMotion(0.34, 0.76) })

      Text(this.tr(entry.label))
        .fontSize(TextStyles.tiny)
        .fontWeight(this.active === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.active === index ? this.accent() : C.text3(this.isDark))
        .opacity(this.active === index ? 1 : 0.82)
        .animation({ duration: 260, curve: Curve.EaseOut })
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      if (this.dragFraction < 0 && this.active !== index) {
        this.onSelect(index);
      }
    })
  }

  private clampFraction(value: number): number {
    if (value < 0) {
      return 0;
    }
    if (value > 3) {
      return 3;
    }
    return value;
  }

  build() {
    Row() {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.glassLevel > 0) {
          this.vibrancyBody()
          this.lensBevel()
        } else {
          this.solidBody()
        }

        if (this.glassLevel >= 2) {
          this.cornerBloom()
        }
        if (this.glassLevel >= 3) {
          this.sideWalls()
        }
        if (this.glassLevel >= 2) {
          this.interactiveHighlight()
        }

        this.selectedBubble()

        Row() {
          this.dockItem(this.entries[0], 0)
          this.dockItem(this.entries[1], 1)
          this.dockItem(this.entries[2], 2)
          this.dockItem(this.entries[3], 3)
        }
        .width('100%')
        .height('100%')
        .padding({ left: 6, right: 6 })

        if (this.glassLevel > 0) {
          Row()
            .width('100%')
            .height('100%')
            .borderRadius(30)
            .border({ width: 0.8, color: this.rimSoft() })
            .hitTestBehavior(HitTestMode.None)

          this.topEdge()
          this.bottomLip()
        }

        Row()
          .width('100%')
          .height('100%')
          .borderRadius(30)
          .border({ width: 0.5, color: this.hairline() })
          .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height(60)
      .borderRadius(30)
      .clip(true)
      .scale({ x: this.pressScale(), y: this.pressScale() })
      .animation({ duration: 320, curve: curves.springMotion(0.3, 0.7) })
      .onClick((event: ClickEvent) => {
        if (this.dragFraction < 0) {
          const target = this.indexAt(event.x);
          if (target !== this.active) {
            this.onSelect(target);
          }
        }
      })
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.pressed = true;
          this.highlightOn = true;
          if (event.touches.length > 0) {
            this.touchX = event.touches[0].x;
          }
        } else if (event.type === TouchType.Move) {
          if (event.touches.length > 0) {
            this.touchX = event.touches[0].x;
          }
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.pressed = false;
          this.highlightOn = false;
        }
      })
      .gesture(
        PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 6 })
          .onActionStart(() => {
            this.dragStart = this.active;
            this.dragFraction = this.active;
          })
          .onActionUpdate((event: GestureEvent) => {
            const width = this.itemWidth();
            if (width <= 0) {
              return;
            }
            this.dragFraction = this.clampFraction(this.dragStart + event.offsetX / width);
          })
          .onActionEnd(() => {
            const target = Math.round(this.fraction());
            this.dragFraction = -1;
            if (target >= 0 && target !== this.active) {
              this.onSelect(target);
            }
          })
          .onActionCancel(() => {
            this.dragFraction = -1;
          })
      )
      .shadow({ radius: 30, color: this.shadowColor(), offsetX: 0, offsetY: 14 })
      .onAreaChange((_oldValue: Area, newValue: Area) => {
        const measured = Number(newValue.width);
        if (!Number.isNaN(measured) && measured > 0) {
          this.dockWidth = measured;
        }
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: Layout.dockMax(this.vpWidth) })
    .height(64)
    .justifyContent(FlexAlign.Center)
    .padding({ left: 16, right: 16 })
  }
}
