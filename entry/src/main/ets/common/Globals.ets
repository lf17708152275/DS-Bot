import { common } from '@kit.AbilityKit';

// Global holders set by EntryAbility so non-UI helpers can reach the context.
export class Globals {
  static context: common.UIAbilityContext | undefined = undefined;

  static setContext(context: common.UIAbilityContext): void {
    Globals.context = context;
  }
}