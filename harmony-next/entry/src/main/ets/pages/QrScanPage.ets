import { promptAction, router } from '@kit.ArkUI';
import { C } from '../common/Theme';
import { AppIcon } from '../common/Icons';

@Entry
@Component
struct QrScanPage {
  @StorageLink('isDark') isDark: boolean = false;
  @State scanOffset: number = 0;
  @State torch: boolean = false;

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Black)

      Column() {
        Row() {
          Row() {
            AppIcon({ name: 'x', iconSize: 18, color: Color.White, strokeWidth: 2.2 })
          }
          .width(40)
          .height(40)
          .justifyContent(FlexAlign.Center)
          .borderRadius(20)
          .backgroundColor('#1AFFFFFF')
          .onClick(() => router.back())

          Blank()

          Text('扫描二维码')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)

          Blank()

          Row() {
            AppIcon({ name: 'camera', iconSize: 18, color: Color.White, strokeWidth: 1.9 })
          }
          .width(40)
          .height(40)
          .justifyContent(FlexAlign.Center)
          .borderRadius(20)
          .backgroundColor('#1AFFFFFF')
        }
        .width('100%')
        .padding({ top: 34 })

        Blank()

        Stack({ alignContent: Alignment.Center }) {
          // Viewfinder
          Column()
            .width(250)
            .height(250)
            .borderRadius(30)
            .backgroundColor('#0AFFFFFF')
            .border({ width: 1, color: '#26FFFFFF' })

          // Corner brackets
          Stack({ alignContent: Alignment.TopStart }) {
            Column()
              .width(38)
              .height(38)
              .border({ width: { top: 3, left: 3 }, color: C.brand })
              .borderRadius({ topLeft: 14 })
            Column()
              .width(38)
              .height(38)
              .border({ width: { top: 3, right: 3 }, color: C.brand })
              .borderRadius({ topRight: 14 })
              .position({ x: 212, y: 0 })
            Column()
              .width(38)
              .height(38)
              .border({ width: { bottom: 3, left: 3 }, color: C.brand })
              .borderRadius({ bottomLeft: 14 })
              .position({ x: 0, y: 212 })
            Column()
              .width(38)
              .height(38)
              .border({ width: { bottom: 3, right: 3 }, color: C.brand })
              .borderRadius({ bottomRight: 14 })
              .position({ x: 212, y: 212 })
          }
          .width(250)
          .height(250)

          // Animated scan line
          Row()
            .width(200)
            .height(2.5)
            .borderRadius(2)
            .linearGradient({
              angle: 90,
              colors: [['#000A59F7', 0.0], ['#CC0A59F7', 0.25], ['#FF4C8DFF', 0.5], ['#CC0A59F7', 0.75], ['#000A59F7', 1.0]]
            })
            .shadow({ radius: 8, color: '#660A59F7', offsetX: 0, offsetY: 0 })
            .offset({ x: 0, y: this.scanOffset - 75 })
            .animation({ duration: 1900, curve: Curve.Linear, iterations: -1, playMode: PlayMode.Alternate })
            .onAppear(() => {
              this.scanOffset = 150;
            })

          Column({ space: 8 }) {
            Stack() {
              AppIcon({ name: 'qr', iconSize: 44, color: '#66FFFFFF', strokeWidth: 1.2 })
            }
            .width(88)
            .height(88)
            .borderRadius(24)
            .backgroundColor('#0AFFFFFF')

            Text('将二维码放入框内')
              .fontSize(12)
              .fontColor('#9FB6D9')
          }
        }
        .width(250)
        .height(250)

        Text('扫描电脑端 Osmium 显示的设备二维码')
          .fontSize(13)
          .fontColor('#C4DAF5FF')
          .margin({ top: 26 })

        Text('自动完成设备发现与安全配对')
          .fontSize(11)
          .fontColor('#6F86A8')
          .margin({ top: 6 })

        Row({ space: 14 }) {
          Column({ space: 7 }) {
            Stack() {
              AppIcon({
                name: this.torch ? 'sun' : 'bolt',
                iconSize: 19,
                color: this.torch ? C.orange : '#CFE0FF',
                strokeWidth: 1.9
              })
            }
            .width(46)
            .height(46)
            .borderRadius(15)
            .backgroundColor(this.torch ? '#33FF9F0A' : '#1AFFFFFF')

            Text('手电筒')
              .fontSize(10.5)
              .fontColor('#9FB6D9')
          }
          .onClick(() => {
            this.torch = !this.torch;
          })

          Column({ space: 7 }) {
            Stack() {
              AppIcon({ name: 'folder', iconSize: 19, color: '#CFE0FF', strokeWidth: 1.9 })
            }
            .width(46)
            .height(46)
            .borderRadius(15)
            .backgroundColor('#1AFFFFFF')

            Text('相册')
              .fontSize(10.5)
              .fontColor('#9FB6D9')
          }
          .onClick(() => promptAction.showToast({ message: '请使用系统相机扫描后再导入' }))

          Column({ space: 7 }) {
            Stack() {
              AppIcon({ name: 'keyboard', iconSize: 19, color: '#CFE0FF', strokeWidth: 1.9 })
            }
            .width(46)
            .height(46)
            .borderRadius(15)
            .backgroundColor('#1AFFFFFF')

            Text('手动输入')
              .fontSize(10.5)
              .fontColor('#9FB6D9')
          }
          .onClick(() => router.back())
        }
        .margin({ top: 30 })

        Blank()

        Row({ space: 6 }) {
          AppIcon({ name: 'qr', iconSize: 13, color: '#9FB6D9', strokeWidth: 1.8 })
          Text('将主机端二维码放入取景框即可连接')
            .fontSize(11)
            .fontColor('#9FB6D9')
        }
        .padding({ left: 12, right: 13, top: 8, bottom: 8 })
        .borderRadius(11)
        .backgroundColor('#14FFFFFF')
        .margin({ bottom: 20 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 24, right: 24 })
    }
    .width('100%')
    .height('100%')
  }
}
