import { THEME_DARK, THEME_LIGHT } from '../data/Models';

export class Palette {
  bg: string = '#F5F6F8';
  ink: string = '#3A3F49';
  ink2: string = '#586071';
  sub: string = '#5A6472';
  accent: string = '#2F7D92';
  card: string = '#FFFFFF';
  home: string = '#EEF1F5';
  hover: string = '#E8EDF3';
  line: string = '#E2E6EC';
  hair: string = '#E5E7EC';
  danger: string = '#A34A5C';
  ok: string = '#55B5C9';
  qing: string = '#55B5C9';
  qingd: string = '#1D5D6C';
  qingDecor: string = '#55B5C9';
  xiang: string = '#E8B04B';
  xiangd: string = '#8A6420';
  moxi: string = '#3A3F49';
  moxid: string = '#2A313A';
  chipQingBg: string = '#E4F1F5';
  chipXiangBg: string = '#FDF5E6';
  tabBg: string = '#F7F8FA';
  buttonBg: string = '#FFFFFF';
  swOffBg: string = '#C9CFDA';
  swOnBg: string = '#55B5C9';
  stepTrack: string = '#D9DEE5';
  stepDone: string = '#55B5C9';
  stepCur: string = '#E8B04B';
  bubbleThem: string = '#ECEEF2';
  bubbleMe: string = '#1D5D6C';
  codeChip: string = '#E2E5EA';
  navbarBg: string = '#FFFFFF';
  divider: string = '#E5E7EC';
  avatarText: string = '#FFFFFF';
  avatarInk: string = '#1F2630';
}

export class Theme {
  static light(): Palette {
    return new Palette();
  }

  static dark(): Palette {
    const p = new Palette();
    p.bg = '#0F1115';
    p.ink = '#E8EDF3';
    p.ink2 = '#98A5B0';
    p.sub = '#8E98A6';
    p.accent = '#55B5C9';
    p.card = '#171A21';
    p.home = '#1B1F27';
    p.hover = '#232833';
    p.line = '#2A303B';
    p.hair = '#2A303B';
    p.danger = '#E05555';
    p.ok = '#55B5C9';
    p.qing = '#55B5C9';
    p.qingd = '#7AD4E4';
    p.qingDecor = '#55B5C9';
    p.xiang = '#E8B04B';
    p.xiangd = '#C5943E';
    p.moxi = '#E8EDF3';
    p.moxid = '#A9B3BF';
    p.chipQingBg = '#1A2A2E';
    p.chipXiangBg = '#2A2418';
    p.tabBg = '#0F1115';
    p.buttonBg = '#171A21';
    p.swOffBg = '#4A5060';
    p.swOnBg = '#55B5C9';
    p.stepTrack = '#3A404B';
    p.stepDone = '#55B5C9';
    p.stepCur = '#E8B04B';
    p.bubbleThem = '#232833';
    p.bubbleMe = '#1D5D6C';
    p.codeChip = '#2A303B';
    p.navbarBg = '#171A21';
    p.divider = '#2A303B';
    p.avatarText = '#FFFFFF';
    p.avatarInk = '#1F2630';
    return p;
  }

  /** 当前是不是深色（角色墨色要按这个取第二档）。 */
  static wantsDark(mode: string, systemDark: boolean): boolean {
    if (mode === THEME_DARK) {
      return true;
    }
    if (mode === THEME_LIGHT) {
      return false;
    }
    return systemDark;
  }

  static resolve(mode: string, systemDark: boolean): Palette {
    if (mode === THEME_DARK) {
      return Theme.dark();
    }
    if (mode === THEME_LIGHT) {
      return Theme.light();
    }
    return systemDark ? Theme.dark() : Theme.light();
  }
}

export class Space {
  static readonly xs: number = 4;
  static readonly sm: number = 8;
  static readonly md: number = 12;
  static readonly lg: number = 16;
  static readonly xl: number = 24;
  static readonly xxl: number = 32;
}

export class Radius {
  static readonly sm: number = 8;
  static readonly md: number = 12;
  static readonly lg: number = 16;
  static readonly xl: number = 20;
  static readonly full: number = 9999;
}

export class FontSize {
  static readonly title: number = 24;
  static readonly body: number = 17;
  /** RN `type.small`（13/18）：分段控件、次级按钮文案。 */
  static readonly small: number = 13;
  static readonly caption: number = 12;
}