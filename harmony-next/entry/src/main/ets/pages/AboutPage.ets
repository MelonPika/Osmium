import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import { C, TextStyles } from '../common/Theme';
import { AppIcon } from '../common/Icons';
import { IconButton, SectionHeader } from '../components/Basics';

@Entry
@Component
struct AboutPage {
  @StorageLink('isDark') isDark: boolean = false;

  private openUrl(url: string): void {
    const context = getContext(this) as common.UIAbilityContext;
    context.openLink(url).catch(() => {
      promptAction.showToast({ message: '无法打开链接' });
    });
  }

  @Builder
  feature(icon: string, title: string, subtitle: string, accent: string) {
    Column({ space: 8 }) {
      Stack() {
        AppIcon({ name: icon, iconSize: 20, color: accent, strokeWidth: 1.9 })
      }
      .width(42)
      .height(42)
      .borderRadius(14)
      .backgroundColor(C.brandSoft(this.isDark))

      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.text(this.isDark))

      Text(subtitle)
        .fontSize(10.5)
        .fontColor(C.text3(this.isDark))
        .textAlign(TextAlign.Center)
        .maxLines(2)
    }
    .layoutWeight(1)
    .padding({ top: 14, bottom: 14, left: 6, right: 6 })
    .borderRadius(18)
    .backgroundColor(C.card(this.isDark))
    .border({ width: 0.7, color: C.line(this.isDark) })
  }

  build() {
    Column() {
      Row() {
        IconButton({
          icon: 'arrowLeft',
          buttonSize: 40,
          fg: C.text(this.isDark),
          bg: C.fill(this.isDark),
          onTap: () => router.back()
        })
        Blank()
        Text('关于')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.text(this.isDark))
        Blank()
        Column()
          .width(40)
          .height(40)
      }
      .width('100%')
      .padding({ left: C.pagePadding, right: C.pagePadding, top: 34, bottom: 8 })

      Scroll() {
        Column() {
          Row({ space: 14 }) {
            Image($r('app.media.osmium_logo'))
              .width(56)
              .height(56)
              .objectFit(ImageFit.Contain)
              .borderRadius(16)

            Column({ space: 4 }) {
              Text('Osmium')
                .fontSize(22)
                .fontWeight(FontWeight.Medium)
                .fontColor(C.text(this.isDark))

              Text('For Harmony NEXT · 远程桌面与游戏串流')
                .fontSize(TextStyles.caption)
                .fontColor(C.text2(this.isDark))

              Row({ space: 6 }) {
                Text('v1.3.0')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(C.brand)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(7)
                  .backgroundColor(C.brandSoft(this.isDark))
                Text('HarmonyOS NEXT')
                  .fontSize(10)
                  .fontColor(C.text2(this.isDark))
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(7)
                  .backgroundColor(C.fill(this.isDark))
              }
              .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding(16)
          .borderRadius(20)
          .backgroundColor(C.card(this.isDark))

          Text('一生万物，万物归一')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor(C.text(this.isDark))
            .letterSpacing(1)
            .width('100%')
            .margin({ top: 24 })

          Text('One As All, All As One')
            .fontSize(11)
            .fontColor(C.brand)
            .letterSpacing(1.2)
            .width('100%')
            .margin({ top: 6 })

          Text('Osmium 是一个开源的远程桌面与游戏串流方案，专注于低延迟、高画质与端到端加密。这个 HarmonyOS 版本使用原生 ArkTS 与鸿蒙设计语言重新构建了移动端体验。')
            .fontSize(13)
            .fontColor(C.text2(this.isDark))
            .lineHeight(22)
            .width('100%')
            .margin({ top: 18 })

          Row({ space: 10 }) {
            this.feature('bolt', '低延迟', 'P2P 直连', C.brand)
            this.feature('video', '高画质', '最高8K、460 FPS', C.purple)
            this.feature('shieldCheck', '更安全', 'AES-256', C.green)
          }
          .width('100%')
          .margin({ top: 16 })

          Row() {
            SectionHeader({ title: '技术栈', isDark: this.isDark })
          }
          .width('100%')
          .margin({ top: 22 })

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(['ArkTS', 'ArkUI', 'HarmonyOS NEXT', 'Stage Model', '@kit.NetworkKit', 'Preferences'],
              (item: string) => {
                Text(item)
                  .fontSize(11.5)
                  .fontColor(C.text2(this.isDark))
                  .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                  .borderRadius(9)
                  .backgroundColor(C.card(this.isDark))
                  .border({ width: 0.7, color: C.line(this.isDark) })
                  .margin({ right: 8, bottom: 8 })
              }, (item: string) => item)
          }
          .width('100%')

          Row() {
            SectionHeader({ title: '链接', isDark: this.isDark })
          }
          .width('100%')
          .margin({ top: 14 })

          Column() {
            Row({ space: 12 }) {
              Stack() {
                AppIcon({ name: 'code', iconSize: 18, color: C.text(this.isDark), strokeWidth: 1.9 })
              }
              .width(38)
              .height(38)
              .borderRadius(12)
              .backgroundColor(this.isDark ? '#1B2130' : '#F2F5FA')
              Column({ space: 2 }) {
                Text('GitHub 仓库')
                  .fontSize(14)
                  .fontColor(C.text(this.isDark))
                Text('github.com/OsmiumRemote/Osmium')
                  .fontSize(10.5)
                  .fontColor(C.text3(this.isDark))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              AppIcon({ name: 'external', iconSize: 15, color: C.text3(this.isDark), strokeWidth: 2 })
            }
            .width('100%')
            .padding(14)
            .onClick(() => this.openUrl('https://github.com/OsmiumRemote/Osmium'))

            Divider()
              .strokeWidth(0.7)
              .color(C.line(this.isDark))
              .margin({ left: 64, right: 14 })

            Row({ space: 12 }) {
              Stack() {
                AppIcon({ name: 'globe', iconSize: 18, color: C.brand, strokeWidth: 1.9 })
              }
              .width(38)
              .height(38)
              .borderRadius(12)
              .backgroundColor(C.brandSoft(this.isDark))
              Column({ space: 2 }) {
                Text('官方网站')
                  .fontSize(14)
                  .fontColor(C.text(this.isDark))
                Text('osmiumremote.org')
                  .fontSize(10.5)
                  .fontColor(C.text3(this.isDark))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              AppIcon({ name: 'external', iconSize: 15, color: C.text3(this.isDark), strokeWidth: 2 })
            }
            .width('100%')
            .padding(14)
            .onClick(() => this.openUrl('https://osmiumremote.org'))
          }
          .width('100%')
          .borderRadius(20)
          .backgroundColor(C.card(this.isDark))
          .border({ width: 0.7, color: C.line(this.isDark) })
          .clip(true)

          Column({ space: 5 }) {
            Text('Osmium For Harmony NEXT')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(C.text3(this.isDark))
            Text('A project of Osmium Dev Team & Xiaobocm')
              .fontSize(10)
              .fontColor(C.text3(this.isDark))
            Text('All rights reserved.')
              .fontSize(10)
              .fontColor(C.text4(this.isDark))
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .margin({ top: 28, bottom: 40 })
        }
        .width('100%')
        .padding({ left: C.pagePadding, right: C.pagePadding, top: 8 })
      }
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.bg(this.isDark))
  }
}
