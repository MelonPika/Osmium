import { promptAction, router } from '@kit.ArkUI';
import { C } from '../common/Theme';
import { AppIcon } from '../common/Icons';
import { SessionParams } from '../models/Models';
import { DeviceIdentity } from '../services/DeviceIdentity';
import { GradientButton, IconButton } from '../components/Basics';

@Entry
@Component
struct AddDevicePage {
  @StorageLink('isDark') isDark: boolean = false;
  @State code: string = '';
  @State name: string = '';

  private pretty(raw: string): string {
    const digits = DeviceIdentity.normalize(raw);
    let out = '';
    for (let i = 0; i < digits.length; i++) {
      if (i === 3 || i === 6) {
        out += ' ';
      }
      out += digits.charAt(i);
    }
    return out;
  }

  private ready(): boolean {
    return this.code.length === 9;
  }

  private submit(): void {
    if (!this.ready()) {
      promptAction.showToast({ message: '请输入 9 位设备码' });
      return;
    }
    const params = new SessionParams();
    params.deviceId = this.code;
    params.deviceName = this.name.trim().length > 0 ? this.name.trim() : '远程设备';
    params.accessCode = '';
    params.sameAccount = true;
    router.replaceUrl({ url: 'pages/SessionPage', params: params });
  }

  @Builder
  step(index: string, title: string, subtitle: string, active: boolean) {
    Column({ space: 6 }) {
      Stack() {
        Text(index)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(active ? Color.White : C.text3(this.isDark))
      }
      .width(30)
      .height(30)
      .borderRadius(10)
      .backgroundColor(active ? C.brand : (this.isDark ? '#1B2130' : '#EEF2F9'))

      Text(title)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.text(this.isDark))
      Text(subtitle)
        .fontSize(10)
        .fontColor(C.text3(this.isDark))
        .textAlign(TextAlign.Center)
        .maxLines(2)
    }
    .layoutWeight(1)
  }

  build() {
    Column() {
      Row() {
        IconButton({
          icon: 'arrowLeft',
          buttonSize: 40,
          fg: C.text(this.isDark),
          bg: C.card(this.isDark),
          onTap: () => router.back()
        })
        Blank()
        Text('添加设备')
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
          Column({ space: 10 }) {
            Stack() {
              AppIcon({ name: 'monitor', iconSize: 30, color: Color.White, strokeWidth: 1.6 })
            }
            .width(64)
            .height(64)
            .borderRadius(21)
            .backgroundColor(C.brand)
            .shadow({ radius: 8, color: '#14000000', offsetX: 0, offsetY: 2 })

            Text('绑定一台新设备')
              .fontSize(23)
              .fontWeight(FontWeight.Bold)
              .fontColor(C.text(this.isDark))

            Text('在电脑端登录同一账号，即可自动发现设备')
              .fontSize(12)
              .fontColor(C.text3(this.isDark))
          }
          .width('100%')
          .padding({ top: 18, bottom: 22 })

          Row({ space: 6 }) {
            this.step('1', '安装主机端', 'Windows / macOS / Linux', true)
            this.step('2', '登录账号', '使用同一 Osmium 账号', true)
            this.step('3', '输入设备码', '9 位数字完成配对', false)
          }
          .width('100%')
          .padding({ top: 16, bottom: 16 })
          .borderRadius(20)
          .backgroundColor(C.card(this.isDark))
          .border({ width: 0.7, color: C.line(this.isDark) })

          Column({ space: 14 }) {
            Row() {
              Text('设备码')
                .fontSize(12)
                .fontColor(C.text3(this.isDark))
              Blank()
              Text('9 位数字')
                .fontSize(11)
                .fontColor(C.text3(this.isDark))
            }
            .width('100%')

            TextInput({ placeholder: '000 000 000', text: this.pretty(this.code) })
              .placeholderColor(C.text3(this.isDark))
              .fontColor(C.text(this.isDark))
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(3)
              .textAlign(TextAlign.Center)
              .backgroundColor(this.isDark ? '#0F1522' : '#F4F7FC')
              .borderRadius(16)
              .height(64)
              .width('100%')
              .maxLength(11)
              .onChange((value: string) => {
                const digits = DeviceIdentity.normalize(value);
                this.code = digits.length > 9 ? digits.substring(0, 9) : digits;
              })

            Text('设备名称（可选）')
              .fontSize(12)
              .fontColor(C.text3(this.isDark))
              .width('100%')

            TextInput({ placeholder: '例如：书房主机', text: this.name })
              .placeholderColor(C.text3(this.isDark))
              .fontColor(C.text(this.isDark))
              .fontSize(15)
              .backgroundColor(this.isDark ? '#0F1522' : '#F4F7FC')
              .borderRadius(14)
              .height(50)
              .width('100%')
              .onChange((value: string) => {
                this.name = value;
              })

            GradientButton({
              label: this.ready() ? '连接并添加' : '输入 9 位设备码',
              icon: 'link',
              isEnabled: this.ready(),
              onTap: () => this.submit()
            })
          }
          .width('100%')
          .padding(18)
          .borderRadius(24)
          .backgroundColor(C.card(this.isDark))
          .border({ width: 0.7, color: C.line(this.isDark) })
          .margin({ top: 14 })

          Row({ space: 12 }) {
            Stack() {
              AppIcon({ name: 'qr', iconSize: 22, color: C.purple, strokeWidth: 1.9 })
            }
            .width(46)
            .height(46)
            .borderRadius(15)
            .backgroundColor(C.purpleSoft(this.isDark))

            Column({ space: 3 }) {
              Text('扫码添加设备')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(C.text(this.isDark))
              Text('扫描电脑端显示的二维码')
                .fontSize(11)
                .fontColor(C.text3(this.isDark))
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            AppIcon({ name: 'chevronRight', iconSize: 16, color: C.text3(this.isDark), strokeWidth: 2 })
          }
          .width('100%')
          .padding(14)
          .borderRadius(18)
          .backgroundColor(C.card(this.isDark))
          .border({ width: 0.7, color: C.line(this.isDark) })
          .margin({ top: 12 })
          .onClick(() => router.pushUrl({ url: 'pages/QrScanPage' }))

          Row({ space: 8 }) {
            AppIcon({ name: 'info', iconSize: 14, color: C.text3(this.isDark), strokeWidth: 2 })
            Text('设备码可在电脑端 Osmium 主界面的「远程访问」中找到。绑定后可在任何地方安全连接。')
              .fontSize(11.5)
              .fontColor(C.text3(this.isDark))
              .lineHeight(18)
              .layoutWeight(1)
          }
          .width('100%')
          .padding(14)
          .borderRadius(16)
          .backgroundColor(this.isDark ? '#141A26' : '#F7F9FD')
          .margin({ top: 16 })

          Column()
            .width('100%')
            .height(40)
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
