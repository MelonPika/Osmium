import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';

export class SystemBars {
  static apply(context: common.UIAbilityContext, isDark: boolean): void {
    try {
      window.getLastWindow(context).then((win: window.Window) => {
        win.setWindowSystemBarProperties({
          statusBarColor: '#00000000',
          navigationBarColor: '#00000000',
          statusBarContentColor: isDark ? '#FFFFFF' : '#000000',
          navigationBarContentColor: isDark ? '#FFFFFF' : '#000000'
        }).catch(() => {
        });
      }).catch(() => {
      });
    } catch (e) {
    }
  }

  static setImmersive(context: common.UIAbilityContext, hide: boolean): void {
    try {
      window.getLastWindow(context).then((win: window.Window) => {
        const bars: Array<'status' | 'navigation'> = hide ? [] : ['status', 'navigation'];
        win.setWindowSystemBarEnable(bars).catch(() => {
        });
      }).catch(() => {
      });
    } catch (e) {
    }
  }
}
