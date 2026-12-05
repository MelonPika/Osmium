import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { Store } from './Store';
import { SystemBars } from '../common/SystemBars';

export class ThemeManager {
  static isSystemDark(context: common.UIAbilityContext): boolean {
    return context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  static resolve(mode: string, context: common.UIAbilityContext): boolean {
    if (mode === 'dark') {
      return true;
    }
    if (mode === 'light') {
      return false;
    }
    return ThemeManager.isSystemDark(context);
  }

  static bootstrap(context: common.UIAbilityContext): void {
    const mode = Store.getString('themeMode', 'system');
    const dark = ThemeManager.resolve(mode, context);
    AppStorage.setOrCreate('themeMode', mode);
    AppStorage.setOrCreate('isDark', dark);
    SystemBars.apply(context, dark);
  }

  static apply(mode: string, context: common.UIAbilityContext): void {
    const dark = ThemeManager.resolve(mode, context);
    AppStorage.setOrCreate('themeMode', mode);
    AppStorage.setOrCreate('isDark', dark);
    Store.setString('themeMode', mode);
    Store.setBool('isDark', dark);
    SystemBars.apply(context, dark);
  }

  static toggle(context: common.UIAbilityContext, isDark: boolean): void {
    const mode = isDark ? 'light' : 'dark';
    ThemeManager.apply(mode, context);
  }
}
