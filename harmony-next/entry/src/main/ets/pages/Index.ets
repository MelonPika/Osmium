import { common } from '@kit.AbilityKit';
import { promptAction, router, window } from '@kit.ArkUI';
import { C, TextStyles } from '../common/Theme';
import { AppIcon } from '../common/Icons';
import {
  AccountSession,
  Device,
  HistoryEntry,
  QuickApp,
  SessionParams
} from '../models/Models';
import { Store } from '../services/Store';
import { ThemeManager } from '../services/ThemeManager';
import { SystemBars } from '../common/SystemBars';
import { OsmiumApi } from '../services/OsmiumApi';
import { DevicesView } from '../views/DevicesView';
import { QuickLaunchView } from '../views/QuickLaunchView';
import { ConnectView } from '../views/ConnectView';
import { MeView } from '../views/MeView';
import { LoginView } from '../views/LoginView';
import { BottomDock } from '../components/Dock';
import { Pill } from '../components/Basics';
import { LaunchSplash } from '../components/Splash';

@Entry
@Component
struct Index {
  @StorageLink('isDark') isDark: boolean = false;
  @StorageLink('themeMode') themeMode: string = 'system';
  @State tab: number = 0;
  @State session: AccountSession | null = null;
  @State devices: Device[] = [];
  @State apps: QuickApp[] = [];
  @State history: HistoryEntry[] = [];
  @State loadingDevices: boolean = false;
  @State loadingApps: boolean = false;
  @State deviceError: string = '';
  @State appError: string = '';
  @State showLogin: boolean = false;
  @State showActions: boolean = false;
  @State actionDevice: Device = new Device();
  @State renaming: boolean = false;
  @State renameText: string = '';
  @State showSplash: boolean = true;

  private lastReload: number = 0;

  aboutToAppear(): void {
    this.bootstrap();
    this.syncSystemBars();
  }

  onPageShow(): void {
    this.history = Store.loadHistory();
    // Returning from the landscape session page must always land back in the
    // portrait shell, even if the session page was torn down mid-rotation.
    const context = getContext(this) as common.UIAbilityContext;
    window.getLastWindow(context).then((win: window.Window) => {
      win.setPreferredOrientation(window.Orientation.PORTRAIT).catch(() => {
      });
    }).catch(() => {
    });
    // Refresh on resume only when the cached list is a minute old; frequent
    // refetches otherwise trip the server's per-client rate limit.
    if (this.session !== null && Date.now() - this.lastReload > 60000) {
      this.reload();
    }
    this.syncSystemBars();
  }

  private syncSystemBars(): void {
    const context = getContext(this) as common.UIAbilityContext;
    SystemBars.apply(context, this.showLogin || this.isDark);
  }

  private bootstrap(): void {
    this.history = Store.loadHistory();
    const saved = Store.loadSession();
    if (saved !== null && !saved.isDemo && (saved.stoken.length === 0 || saved.ltoken.length === 0)) {
      // Older builds persisted an empty-token "session" after a captcha
      // challenge. Drop it so the user is asked to sign in again.
      Store.saveSession(null);
      Store.clearDevices();
      this.session = null;
      this.showLogin = true;
      return;
    }
    this.session = saved;
    if (this.session === null) {
      this.showLogin = true;
      return;
    }
    this.showLogin = false;
    // Paint the last known device list immediately. Skip the network when the
    // cache is only seconds old so rapid relaunches do not trip the server's
    // per-client rate limit.
    this.devices = Store.loadDevices();
    this.lastReload = Store.getNumber('devices_synced_at', 0);
    if (this.lastReload === 0 || Date.now() - this.lastReload > 30000) {
      this.reload();
    }
  }

  private async reload(force: boolean = false): Promise<void> {
    const current = this.session;
    if (current === null) {
      return;
    }
    this.lastReload = Date.now();
    // Automatic refreshes back off after a 429. Pull-to-refresh and the retry
    // buttons pass force=true so the user is never locked out.
    if (!force && Store.getNumber('devices_cooldown_until', 0) > Date.now()) {
      this.loadingDevices = false;
      this.loadingApps = false;
      // Keep showing the cached list without a noisy banner; only warn when we
      // have nothing to display.
      if (this.devices.length === 0) {
        this.deviceError = '请求过于频繁，请稍后再试';
        this.appError = '请求过于频繁，请稍后再试';
      }
      return;
    }
    this.loadingDevices = true;
    this.loadingApps = true;
    this.deviceError = '';
    this.appError = '';

    try {
      const deviceOutcome = await OsmiumApi.fetchDevices(current);
      this.loadingDevices = false;
      if (deviceOutcome.ok) {
        this.devices = deviceOutcome.devices;
        this.deviceError = '';
        Store.saveDevices(this.devices);
        Store.setNumber('devices_synced_at', Date.now());
        Store.setNumber('devices_cooldown_until', 0);
      } else {
        this.deviceError = deviceOutcome.message;
        if (deviceOutcome.rateLimited) {
          Store.setNumber('devices_cooldown_until', Date.now() + 300000);
          this.loadingApps = false;
          if (this.devices.length === 0) {
            this.appError = deviceOutcome.message;
          } else {
            // Cached devices are still perfectly usable; a background 429 is
            // not worth a warning banner.
            this.deviceError = '';
            this.appError = '';
          }
          return;
        }
      }

      const appOutcome = await OsmiumApi.fetchQuickApps(current);
      this.loadingApps = false;
      if (appOutcome.ok) {
        this.apps = appOutcome.apps;
        this.appError = '';
      } else {
        this.appError = appOutcome.message;
      }
    } catch (e) {
      const err = e as Error;
      console.info('Osmium reload failed: ' + (err.message === undefined ? 'unknown' : err.message));
      this.loadingDevices = false;
      this.loadingApps = false;
      this.deviceError = '设备数据解析失败，请稍后重试';
      this.appError = '快捷启动数据解析失败，请稍后重试';
    }
  }

  private toast(message: string): void {
    promptAction.showToast({ message: message, duration: 2200 });
  }

  private openSession(deviceId: string, deviceName: string, accessCode: string, sameAccount: boolean): void {
    const entry = new HistoryEntry();
    entry.deviceId = deviceId;
    entry.deviceName = deviceName;
    entry.accessCode = accessCode;
    entry.sameAccount = sameAccount;
    entry.lastConnectedAt = Math.floor(Date.now() / 1000);
    Store.addHistory(entry);
    this.history = Store.loadHistory();

    const params = new SessionParams();
    params.deviceId = deviceId;
    params.deviceName = deviceName;
    params.accessCode = accessCode;
    params.sameAccount = sameAccount;
    router.pushUrl({ url: 'pages/SessionPage', params: params });
  }

  private connectDevice(device: Device): void {
    this.openSession(device.deviceId, device.displayName(), '', true);
  }

  private openActions(device: Device): void {
    this.actionDevice = device;
    this.renaming = false;
    this.renameText = device.displayName();
    this.showActions = true;
  }

  private removeHistory(entry: HistoryEntry): void {
    const next: HistoryEntry[] = [];
    for (let i = 0; i < this.history.length; i++) {
      if (this.history[i].deviceId !== entry.deviceId) {
        next.push(this.history[i]);
      }
    }
    Store.saveHistory(next);
    this.history = next;
  }

  private themeLabel(): string {
    if (this.themeMode === 'light') {
      return '浅色';
    }
    if (this.themeMode === 'dark') {
      return '深色';
    }
    return '跟随系统';
  }

  private cycleTheme(): void {
    let next = 'system';
    if (this.themeMode === 'system') {
      next = 'light';
    } else if (this.themeMode === 'light') {
      next = 'dark';
    } else {
      next = 'system';
    }
    const context = getContext(this) as common.UIAbilityContext;
    ThemeManager.apply(next, context);
  }

  private logout(): void {
    AlertDialog.show({
      title: '退出登录',
      message: '退出后本机将清除账号令牌，设备列表需要重新登录后同步。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '退出',
        fontColor: C.red,
        action: () => {
          Store.saveSession(null);
          Store.clearDevices();
          this.session = null;
          this.devices = [];
          this.apps = [];
          this.showLogin = true;
          this.syncSystemBars();
          this.toast('已退出登录');
        }
      }
    });
  }

  private async applyRename(): Promise<void> {
    const name = this.renameText.trim();
    if (name.length === 0) {
      this.toast('设备名称不能为空');
      return;
    }
    const current = this.session;
    if (current !== null) {
      const result = await OsmiumApi.renameDevice(current, this.actionDevice.deviceId, name);
      if (!result.ok) {
        this.toast(result.message);
        return;
      }
    }
    const next: Device[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      const device = this.devices[i];
      if (device.deviceId === this.actionDevice.deviceId) {
        device.customName = name;
        device.tags = device.buildTags();
      }
      next.push(device);
    }
    this.devices = next;
    this.actionDevice.customName = name;
    Store.saveDevices(this.devices);
    this.renaming = false;
    this.toast('设备已重命名');
  }

  private async powerDevice(): Promise<void> {
    const current = this.session;
    const action = this.actionDevice.isOnline ? 'shutdown' : 'wake';
    if (current !== null) {
      const result = await OsmiumApi.powerDevice(current, this.actionDevice.deviceId, action);
      if (!result.ok) {
        this.toast(result.message);
        return;
      }
    }
    this.toast(action === 'wake' ? '已发送开机指令' : '已发送关机指令');
  }

  private removeDevice(): void {
    const device = this.actionDevice;
    AlertDialog.show({
      title: '移除设备',
      message: '确定要从账号中移除「' + device.displayName() + '」吗？此操作不会卸载主机端。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '移除',
        fontColor: C.red,
        action: () => {
          this.performRemove(device);
        }
      }
    });
  }

  private async performRemove(device: Device): Promise<void> {
    const current = this.session;
    if (current !== null) {
      const result = await OsmiumApi.removeDevice(current, device.deviceId);
      if (!result.ok) {
        this.toast(result.message);
        return;
      }
    }
    const next: Device[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].deviceId !== device.deviceId) {
        next.push(this.devices[i]);
      }
    }
    this.devices = next;
    Store.saveDevices(this.devices);
    this.showActions = false;
    this.toast('设备已移除');
  }

  private onLoginSuccess(session: AccountSession): void {
    this.session = session;
    this.showLogin = false;
    this.syncSystemBars();
    this.toast('欢迎回来，' + session.displayName());
    this.reload(true);
  }

  @Builder
  sheetAction(icon: string, title: string, subtitle: string, accent: string, danger: boolean, action: () => void) {
    Row({ space: 12 }) {
      Stack() {
        AppIcon({
          name: icon,
          iconSize: 18,
          color: danger ? C.red : accent,
          strokeWidth: 1.9
        })
      }
      .width(40)
      .height(40)
      .borderRadius(13)
      .backgroundColor(danger ? C.redSoft(this.isDark) : C.brandSoft(this.isDark))

      Column({ space: 2 }) {
        Text(title)
          .fontSize(15)
          .fontColor(danger ? C.red : C.text(this.isDark))
          .fontWeight(FontWeight.Medium)
        if (subtitle.length > 0) {
          Text(subtitle)
            .fontSize(10.5)
            .fontColor(C.text3(this.isDark))
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      AppIcon({ name: 'chevronRight', iconSize: 15, color: C.text3(this.isDark), strokeWidth: 2 })
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .onClick(action)
  }

  @Builder
  deviceSheet() {
    Column({ space: 6 }) {
      Row({ space: 12 }) {
        Stack() {
          AppIcon({
            name: this.actionDevice.isComputer() ? 'monitor' : 'phone',
            iconSize: 22,
            color: C.brand,
            strokeWidth: 1.7
          })
        }
        .width(48)
        .height(48)
        .borderRadius(12)
        .backgroundColor(C.brandSoft(this.isDark))

        Column({ space: 3 }) {
          Text(this.actionDevice.displayName())
            .fontSize(TextStyles.title)
            .fontWeight(FontWeight.Medium)
            .fontColor(C.text(this.isDark))
            .maxLines(1)
          Text(this.actionDevice.deviceId)
            .fontSize(TextStyles.tiny)
            .fontColor(C.text3(this.isDark))
            .letterSpacing(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Pill({
          text: this.actionDevice.isOnline ? '在线' : '离线',
          fg: this.actionDevice.isOnline ? C.green : C.text3(this.isDark),
          bg: this.actionDevice.isOnline ? C.greenSoft(this.isDark) : C.fill(this.isDark),
          dot: true
        })
      }
      .width('100%')
      .padding({ top: 8, bottom: 10 })

      Divider()
        .strokeWidth(0.7)
        .color(C.line(this.isDark))

      if (this.renaming) {
        Column({ space: 10 }) {
          TextInput({ placeholder: '新的设备名称', text: this.renameText })
            .placeholderColor(C.text3(this.isDark))
            .fontColor(C.text(this.isDark))
            .fontSize(TextStyles.body2)
            .height(48)
            .borderRadius(C.radiusSmall)
            .backgroundColor(C.fill(this.isDark))
            .onChange((value: string) => {
              this.renameText = value;
            })

          Row({ space: 10 }) {
            Text('取消')
              .fontSize(TextStyles.body2)
              .fontColor(C.text2(this.isDark))
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(44)
              .borderRadius(22)
              .backgroundColor(C.fill(this.isDark))
              .onClick(() => {
                this.renaming = false;
              })

            Row() {
              Text('保存')
                .fontSize(TextStyles.body2)
                .fontWeight(FontWeight.Medium)
                .fontColor(Color.White)
            }
            .justifyContent(FlexAlign.Center)
            .layoutWeight(1)
            .height(44)
            .borderRadius(22)
            .backgroundColor(C.brand)
            .onClick(() => {
              this.applyRename();
            })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ top: 10, bottom: 6 })
      } else {
        this.sheetAction('play', '连接到设备', '开始远程桌面或游戏串流', C.brand, false, () => {
          this.showActions = false;
          this.connectDevice(this.actionDevice);
        })
        this.sheetAction('edit', '重命名设备', '仅修改本账号中的显示名称', C.brand, false, () => {
          this.renaming = true;
        })
        if (this.actionDevice.allowRemotePower) {
          this.sheetAction('power', this.actionDevice.isOnline ? '远程关机' : '远程开机',
            '通过主机端执行电源操作', C.brand, false, () => {
              this.powerDevice();
            })
        }
        this.sheetAction('trash', '移除设备', '从账号设备列表中删除', C.red, true, () => {
          this.removeDevice();
        })
      }

      Column()
        .width('100%')
        .height(10)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 16 })
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(C.bg(this.isDark))

      if (this.showLogin) {
        LoginView({
          isDark: this.isDark,
          onSuccess: (session: AccountSession) => this.onLoginSuccess(session)
        })
      } else {
        Stack({ alignContent: Alignment.Bottom }) {
          Column() {
            Swiper() {
              DevicesView({
                isDark: this.isDark,
                devices: this.devices,
                userName: this.session !== null ? this.session.displayName() : '访客',
                avatarText: this.session !== null ? this.session.initial() : 'O',
                loading: this.loadingDevices,
                error: this.deviceError,
                onConnect: (device: Device) => this.connectDevice(device),
                onMore: (device: Device) => this.openActions(device),
                onAdd: () => router.pushUrl({ url: 'pages/AddDevicePage' }),
                onScan: () => router.pushUrl({ url: 'pages/QrScanPage' }),
                onHistory: () => {
                  this.tab = 2;
                },
                onRefresh: () => {
                  this.reload(true);
                },
                onLogin: () => {
                  this.showLogin = true;
                },
                onAccount: () => {
                  this.tab = 3;
                }
              })

              QuickLaunchView({
                isDark: this.isDark,
                apps: this.apps,
                loading: this.loadingApps,
                error: this.appError,
                onLaunch: (app: QuickApp) => {
                  this.openSession(app.deviceId, app.deviceName, '', true);
                },
                onRefresh: () => {
                  this.reload(true);
                }
              })

              ConnectView({
                isDark: this.isDark,
                history: this.history,
                onConnect: (deviceId: string, accessCode: string, sameAccount: boolean) => {
                  this.openSession(deviceId, '远程设备', accessCode, sameAccount);
                },
                onScan: () => router.pushUrl({ url: 'pages/QrScanPage' }),
                onRemoveHistory: (entry: HistoryEntry) => this.removeHistory(entry)
              })

              MeView({
                isDark: this.isDark,
                session: this.session,
                deviceCount: this.devices.length,
                appCount: this.apps.length,
                themeLabel: this.themeLabel(),
                onLogin: () => {
                  this.showLogin = true;
                },
                onLogout: () => this.logout(),
                onSettings: () => router.pushUrl({ url: 'pages/SettingsPage' }),
                onAbout: () => router.pushUrl({ url: 'pages/AboutPage' }),
                onTheme: () => this.cycleTheme(),
                onHelp: () => this.toast('帮助文档即将上线，可访问 osmiumremote.org')
              })
            }
            .index(this.tab)
            .loop(false)
            .indicator(false)
            .duration(300)
            .curve(Curve.EaseOut)
            .width('100%')
            .layoutWeight(1)
            .onChange((index: number) => {
              this.tab = index;
            })
          }
          .width('100%')
          .height('100%')
          .padding({ top: 34 })

          BottomDock({
            active: this.tab,
            isDark: this.isDark,
            onSelect: (index: number) => {
              this.tab = index;
            },
            onScan: () => router.pushUrl({ url: 'pages/QrScanPage' })
          })
          .margin({ bottom: 14 })
        }
        .width('100%')
        .height('100%')
      }

      if (this.showSplash) {
        LaunchSplash({
          isDark: this.isDark,
          onDone: () => {
            this.showSplash = false;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showActions, this.deviceSheet(), {
      height: 430,
      dragBar: true,
      backgroundColor: C.card(this.isDark),
      onDisappear: () => {
        this.showActions = false;
        this.renaming = false;
      }
    })
  }
}
