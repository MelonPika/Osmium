import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { Store } from '../services/Store';
import { ThemeManager } from '../services/ThemeManager';

const DOMAIN = 0x0F1E;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'Osmium', 'Failed to set colorMode: %{public}s', JSON.stringify(err));
    }
    Store.init(this.context);
    ThemeManager.bootstrap(this.context);
    hilog.info(DOMAIN, 'Osmium', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'Osmium', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    const mainWindow = windowStage.getMainWindowSync();
    mainWindow.setWindowLayoutFullScreen(true).catch(() => {
    });
    // The phone shell is portrait; the session page switches to landscape
    // on its own and restores portrait when it closes.
    mainWindow.setPreferredOrientation(window.Orientation.PORTRAIT).catch(() => {
    });
    const dark = ThemeManager.resolve(Store.getString('themeMode', 'system'), this.context);
    mainWindow.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: dark ? '#FFFFFF' : '#000000',
      navigationBarContentColor: dark ? '#FFFFFF' : '#000000'
    }).catch(() => {
    });

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'Osmium', 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      ThemeManager.bootstrap(this.context);
      hilog.info(DOMAIN, 'Osmium', 'Succeeded in loading content');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'Osmium', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'Osmium', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'Osmium', 'Ability onBackground');
  }
}
