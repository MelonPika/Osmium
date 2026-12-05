/**
 * Osmium HarmonyOS design tokens.
 *
 * Follows the HarmonyOS Design baseline: a 4vp spacing grid, a restrained
 * single accent, neutral surfaces and text hierarchy built from opacity.
 * Everything is a semantic token so light/dark stay consistent.
 */
export class C {
  // Brand & semantic colors (HarmonyOS system palette).
  static brand: string = '#0A59F7';
  static brandPressed: string = '#0847CE';
  static brandDeep: string = '#003FB8';
  static brandLight: string = '#4C8DFF';
  static cyan: string = '#00C8FF';
  static purple: string = '#7B61FF';
  static pink: string = '#FF5C93';
  static green: string = '#64BB5C';
  static orange: string = '#ED6F21';
  static yellow: string = '#F7B500';
  static red: string = '#E84026';
  static white: string = '#FFFFFF';

  // Surfaces.
  static bg(isDark: boolean): string {
    return isDark ? '#000000' : '#F1F3F5';
  }

  static bgAlt(isDark: boolean): string {
    return isDark ? '#0D0D0D' : '#F5F6F7';
  }

  static card(isDark: boolean): string {
    return isDark ? '#1C1C1E' : '#FFFFFF';
  }

  static cardSoft(isDark: boolean): string {
    return isDark ? '#2C2C2E' : '#F5F6F7';
  }

  static cardGlass(isDark: boolean): string {
    return isDark ? '#F21C1C1E' : '#F2FFFFFF';
  }

  // Translucent surface for the floating, blurred navigation dock. These are
  // explicit light/dark values rather than system blur materials, because the
  // app can force a dark theme while the system stays light.
  static glass(isDark: boolean): string {
    return isDark ? '#F01C1C1E' : '#F5FFFFFF';
  }

  static glassStroke(isDark: boolean): string {
    return isDark ? '#24FFFFFF' : '#14182431';
  }

  static glassShadow(isDark: boolean): string {
    return isDark ? '#73000000' : '#1F1A2B4A';
  }

  static fill(isDark: boolean): string {
    return isDark ? '#262628' : '#F1F3F5';
  }

  static fillStrong(isDark: boolean): string {
    return isDark ? '#3A3A3C' : '#E8EAED';
  }

  // Text hierarchy (90% / 60% / 40% opacity, like the platform spec).
  static text(isDark: boolean): string {
    return isDark ? '#E6E6E6' : '#182431';
  }

  static text2(isDark: boolean): string {
    return isDark ? '#99FFFFFF' : '#99182431';
  }

  static text3(isDark: boolean): string {
    return isDark ? '#66FFFFFF' : '#66182431';
  }

  static text4(isDark: boolean): string {
    return isDark ? '#3DFFFFFF' : '#3D182431';
  }

  static line(isDark: boolean): string {
    return isDark ? '#1FFFFFFF' : '#0D182431';
  }

  static lineStrong(isDark: boolean): string {
    return isDark ? '#33FFFFFF' : '#1A182431';
  }

  static brandSoft(isDark: boolean): string {
    return isDark ? '#26305AFF' : '#EAF1FE';
  }

  static greenSoft(isDark: boolean): string {
    return isDark ? '#2664BB5C' : '#EAF6E8';
  }

  static orangeSoft(isDark: boolean): string {
    return isDark ? '#26ED6F21' : '#FDF0E6';
  }

  static redSoft(isDark: boolean): string {
    return isDark ? '#26E84026' : '#FDEDEB';
  }

  static purpleSoft(isDark: boolean): string {
    return isDark ? '#267B61FF' : '#F1EDFF';
  }

  static cyanSoft(isDark: boolean): string {
    return isDark ? '#2600C8FF' : '#E6F8FE';
  }

  static yellowSoft(isDark: boolean): string {
    return isDark ? '#26F7B500' : '#FFF8E1';
  }

  static shadowColor(isDark: boolean): string {
    return isDark ? '#40000000' : '#0A000000';
  }

  // 4vp spacing scale.
  static pagePadding: number = 16;
  static gap: number = 12;
  static sectionGap: number = 24;

  // Radius scale.
  static radius: number = 16;
  static radiusSmall: number = 12;
  static radiusLarge: number = 24;
  static radiusFull: number = 999;
}

export class TextStyles {
  static hero: number = 28;
  static title: number = 20;
  static section: number = 16;
  static body: number = 16;
  static body2: number = 14;
  static caption: number = 12;
  static tiny: number = 11;
}
