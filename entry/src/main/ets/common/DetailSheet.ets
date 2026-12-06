import { Corners } from './InterfaceStyle';
import { palette } from './Theme';

function changeSheetDepth(delta: number): void {
  const depth = AppStorage.get<number>('detailSheetDepth') || 0;
  AppStorage.setOrCreate('detailSheetDepth', Math.max(0, depth + delta));
}

export function detailSheet(dark: boolean, title: string, dismiss?: (action: DismissSheetAction) => void): SheetOptions {
  return {
    height: '85%', preferType: SheetType.BOTTOM, showClose: true, dragBar: false,
    radius: { topLeft: Corners.card, topRight: Corners.card, bottomLeft: 0, bottomRight: 0 },
    title: { title: title }, backgroundColor: palette(dark).background,
    maskColor: dark ? '#36000000' : '#220D1720',
    onWillAppear: () => changeSheetDepth(1), onWillDisappear: () => changeSheetDepth(-1),
    onWillDismiss: dismiss
  };
}
