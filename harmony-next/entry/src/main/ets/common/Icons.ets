/**
 * HarmonyOS Symbol bridge.
 *
 * HarmonyOS ships a first-party symbol library (see
 * https://developer.huawei.com/consumer/cn/design/harmonyos-symbol/).
 * Every glyph in the app is resolved through this map so the whole product
 * follows the platform visual language instead of shipping hand-drawn paths.
 */
export class Icons {
  static symbol(name: string): Resource {
    switch (name) {
      // Devices & objects.
      case 'monitor':
        return $r('sys.symbol.computer');
      case 'laptop':
        return $r('sys.symbol.matebook');
      case 'phone':
        return $r('sys.symbol.phone');
      case 'tablet':
        return $r('sys.symbol.pad');
      case 'devices':
        return $r('sys.symbol.pc_and_phone_fill');
      case 'server':
      case 'cpu':
        return $r('sys.symbol.externaldrive');
      case 'keyboard':
        return $r('sys.symbol.keyboard');
      case 'mouse':
      case 'mousePointer':
      case 'cursor':
        return $r('sys.symbol.mouse');
      case 'battery':
        return $r('sys.symbol.battery');
      case 'camera':
        return $r('sys.symbol.camera');
      case 'video':
        return $r('sys.symbol.video');
      case 'gamepad':
        return $r('sys.symbol.gamecontroller');
      case 'headphones':
        return $r('sys.symbol.headphones');
      case 'mic':
        return $r('sys.symbol.mic');
      case 'micOff':
        return $r('sys.symbol.mic_slash');
      case 'volume':
        return $r('sys.symbol.speaker_wave_3');
      case 'volumeOff':
        return $r('sys.symbol.speaker_slash');
      case 'timer':
        return $r('sys.symbol.timer');
      case 'clock':
        return $r('sys.symbol.clock');
      case 'history':
        return $r('sys.symbol.arrow_counterclockwise_clock');
      case 'route':
        return $r('sys.symbol.route');
      case 'signal':
        return $r('sys.symbol.signal');
      case 'wifi':
        return $r('sys.symbol.wifi');
      case 'wifiOff':
        return $r('sys.symbol.wifi_slash');
      case 'cloud':
        return $r('sys.symbol.icloud');
      case 'cloudCheck':
        return $r('sys.symbol.checkmark_icloud_fill');
      case 'globe':
        return $r('sys.symbol.translate');
      case 'website':
        return $r('sys.symbol.link');
      case 'translate':
      case 'language':
        return $r('sys.symbol.translate');
      case 'mail':
        return $r('sys.symbol.envelope');
      case 'key':
        return $r('sys.symbol.key');
      case 'lock':
        return $r('sys.symbol.lock');
      case 'unlock':
        return $r('sys.symbol.lock_open');
      case 'shield':
      case 'shieldCheck':
        return $r('sys.symbol.shield_checkered');

      // Navigation & controls.
      case 'home':
        return $r('sys.symbol.house');
      case 'user':
        return $r('sys.symbol.person');
      case 'settings':
        return $r('sys.symbol.gearshape');
      case 'search':
        return $r('sys.symbol.magnifyingglass');
      case 'plus':
        return $r('sys.symbol.plus');
      case 'addCircle':
        return $r('sys.symbol.plus_circle');
      case 'removeCircle':
        return $r('sys.symbol.minus_circle');
      case 'x':
      case 'close':
        return $r('sys.symbol.xmark');
      case 'check':
        return $r('sys.symbol.checkmark');
      case 'checkCircle':
        return $r('sys.symbol.checkmark_circle');
      case 'alert':
        return $r('sys.symbol.exclamationmark_triangle');
      case 'info':
        return $r('sys.symbol.info_circle');
      case 'help':
        return $r('sys.symbol.questionmark_circle');
      case 'chevronRight':
        return $r('sys.symbol.chevron_right');
      case 'chevronLeft':
        return $r('sys.symbol.chevron_left');
      case 'chevronDown':
        return $r('sys.symbol.chevron_down');
      case 'chevronUp':
        return $r('sys.symbol.chevron_up');
      case 'arrowLeft':
        return $r('sys.symbol.arrow_left');
      case 'arrowRight':
        return $r('sys.symbol.arrow_right');
      case 'arrowUp':
        return $r('sys.symbol.arrow_up');
      case 'arrowDown':
        return $r('sys.symbol.arrow_down');
      case 'arrowUpRight':
      case 'external':
        return $r('sys.symbol.arrow_up_right');
      case 'expand':
        return $r('sys.symbol.arrow_up_left_and_arrow_down_right');
      case 'compress':
        return $r('sys.symbol.arrow_down_right_and_arrow_up_left');
      case 'logout':
        return $r('sys.symbol.arrow_right_to_line');
      case 'more':
        return $r('sys.symbol.ellipsis_circle');
      case 'menu':
      case 'drag':
        return $r('sys.symbol.line_3_horizontal');
      case 'refresh':
      case 'sync':
      case 'rotate':
        return $r('sys.symbol.arrow_2_circlepath');
      case 'download':
        return $r('sys.symbol.arrow_down_to_line');
      case 'upload':
        return $r('sys.symbol.upload');
      case 'shutdown':
      case 'power':
        return $r('sys.symbol.power');
      case 'scan':
      case 'qr':
        return $r('sys.symbol.qrcode');
      case 'link':
        return $r('sys.symbol.link');
      case 'bolt':
        return $r('sys.symbol.bolt');
      case 'star':
        return $r('sys.symbol.star');
      case 'heart':
        return $r('sys.symbol.heart');
      case 'crown':
        return $r('sys.symbol.crown_fill');
      case 'rocket':
        return $r('sys.symbol.paperplane');
      case 'bell':
        return $r('sys.symbol.bell');
      case 'pin':
        return $r('sys.symbol.pin');
      case 'play':
        return $r('sys.symbol.play_fill');
      case 'pause':
        return $r('sys.symbol.pause_fill');
      case 'playCircle':
        return $r('sys.symbol.play_circle');
      case 'eye':
        return $r('sys.symbol.eye');
      case 'eyeOff':
        return $r('sys.symbol.eye_slash');

      // Files & misc.
      case 'folder':
        return $r('sys.symbol.folder');
      case 'file':
        return $r('sys.symbol.doc_text');
      case 'copy':
        return $r('sys.symbol.doc_text_on_doc_text');
      case 'layers':
        return $r('sys.symbol.square_stack_3d');
      case 'trash':
        return $r('sys.symbol.trash');
      case 'edit':
      case 'pen':
        return $r('sys.symbol.square_and_pencil');
      case 'palette':
        return $r('sys.symbol.paintpalette');
      case 'sparkles':
        return $r('sys.symbol.wand_and_stars');
      case 'chat':
        return $r('sys.symbol.message');
      case 'phoneCall':
        return $r('sys.symbol.phone');
      case 'terminal':
      case 'code':
        return $r('sys.symbol.code');
      case 'hand':
        return $r('sys.symbol.hand_point_up_tap');
      case 'moon':
        return $r('sys.symbol.moon');
      case 'sun':
        return $r('sys.symbol.sun');
      case 'grid':
        return $r('sys.symbol.square_grid_2x2');
      case 'default':
        return $r('sys.symbol.info_circle');
    }
    return $r('sys.symbol.info_circle');
  }
}

/**
 * Single icon primitive used across the app. It exposes the same surface as
 * the previous path based component so call sites stayed untouched while the
 * rendering moved to native HarmonyOS Symbols.
 */
@Component
export struct AppIcon {
  @Prop name: string = 'monitor';
  @Prop iconSize: number = 22;
  @Prop color: ResourceColor = '#FFFFFF';
  @Prop filled: boolean = false;
  @Prop strokeWidth: number = 1.8;

  private weight(): FontWeight {
    if (this.filled || this.strokeWidth >= 2.05) {
      return FontWeight.Bold;
    }
    if (this.strokeWidth >= 1.9) {
      return FontWeight.Medium;
    }
    return FontWeight.Regular;
  }

  @StorageLink('lang') lang: string = 'zh-Hans';

  build() {
    SymbolGlyph(Icons.symbol(this.name))
      .fontSize(this.iconSize)
      .fontColor([this.color])
      .fontWeight(this.weight())
  }
}
