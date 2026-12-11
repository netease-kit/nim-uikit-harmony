/*
 *  Copyright (c) 2022 NetEase, Inc. All rights reserved.
 *  Use of this source code is governed by a MIT license that can be
 *  found in the LICENSE file.
 */

export { Logger } from './src/main/ets/utils/Logger';
export { FeatureFlags } from './src/main/ets/constants/FeatureFlags';
export { ServiceRegistry, ServiceKeys } from './src/main/ets/service/ServiceRegistry';


export { RouteNames } from './src/main/ets/constants/RouteNames';

export type { ConversationOpenHandler } from './src/main/ets/model/ConversationOpenIntent';

export { ConversationRouteKind, ConversationOpenSource, ConversationRouteKey, ConversationOpenIntent, ConversationOpenRegistry, conversationOpenRegistry } from './src/main/ets/model/ConversationOpenIntent';

export { BreakpointSystem, BreakPointType } from './src/main/ets/utils/BreakpointSystem';

export { NavigationBackBuilder } from './src/main/ets/builder/NavigationBackBuilder';

export { NavigationTitleBuilder } from './src/main/ets/builder/NavigationTitleBuilder';

export { ViewItemBuilder } from './src/main/ets/builder/ViewItemBuilder';

export { CustomLoadMoreBuilder } from './src/main/ets/builder/CustomLoadMoreBuilder';

export { CommonTextInput } from './src/main/ets/builder/CommonTextInput';

export { CommonEmptyResult } from './src/main/ets/builder/CommonEmptyResult';

export { NetworkBrokenBuilder } from './src/main/ets/builder/NetworkBrokenBuilder';

export { ListGroupHeader } from './src/main/ets/builder/ListGroupHeader';

export { DoubleAlertDialog } from './src/main/ets/builder/DoubleAlertDialog';
export { VerticalAlertDialog } from './src/main/ets/builder/VerticalAlertDialog';

export type { ViewItem } from './src/main/ets/model/ViewItem';

export type { ViewItemArrow } from './src/main/ets/model/ViewItemArrow';

export type { ViewItemSwitch } from './src/main/ets/model/ViewItemSwitch';

export { CommonAvatar, AvatarItem, AvatarColorUntil, buildAvatar } from './src/main/ets/view/CommonAvatar'

export { initalLetter, StringIsEmpty, TailString, GetUnreadCountStr } from './src/main/ets/extend/StringExtend';

export { NECommonUtils } from './src/main/ets/utils/NECommonUtils';

export { FileUtils } from './src/main/ets/utils/FileUtil';

export { JSONUtil } from './src/main/ets/utils/JSONUtil';

export { MediaUtils } from './src/main/ets/utils/MediaUtils';

export { SelectResult } from './src/main/ets/utils/MediaUtils';

export { PermissionsUtils } from './src/main/ets/utils/PermissionsUtils';

export { PermissionsRequestResult } from './src/main/ets/utils/PermissionsUtils';

export {
  AppLanguageCode,
  CommonConstants,
  TranslationLanguageCode,
  SUPPORTED_TRANSLATION_LANGUAGES
} from './src/main/ets/constants/CommonConstants';
export {
  getCurrentSystemLanguage,
  getEffectiveAppLanguage,
  getStoredAppLanguage,
  isEnglishSystemLanguage,
  normalizeAppLanguage,
  resolveEffectiveAppLanguage
} from './src/main/ets/utils/AppLanguageUtils'


export { ReportWebParams } from './src/main/ets/model/ReportWebParams'

export { DateConst } from './src/main/ets/constants/DateConst';

export { DateUtil } from './src/main/ets/utils/DateUtil';

export { ChooseAvatarDialog } from './src/main/ets/view/ChooseAvatarDialog';

export { windowSizeManager } from './src/main/ets/utils/WindowSizeManagers';

export { ImagesIndexModel } from './src/main/ets/ImageViewDialog/model/ImagesIndexModel';

export { CommonChooseDialog } from './src/main/ets/view/CommonChooseDialog';

export { ImageViewDialog } from './src/main/ets/ImageViewDialog/ImageViewDialog';

export { VideoViewerDialog } from './src/main/ets/VideoViewDialog/VideoViewDialog';

export { CommonConfirmDialog } from './src/main/ets/view/CommonConfirmDialog'

export { MatchSearchText } from './src/main/ets/view/MatchSearchText'

export {
  ContextActionDecision,
  ContextActionTrigger,
  resolveContextAction,
  shouldOpenContextAction,
  shouldDismissSelectionOnTouch,
  shouldCloseMouseSelectionOnCollapse,
  MOUSE_MENU_SETTLE_MS,
  TOUCH_MENU_SETTLE_MS
} from './src/main/ets/utils/ContextActionPolicy'

export {CommonLongLoadingProgress } from './src/main/ets/builder/CommonLongLoadingProgress'

export { BreakpointConstants} from './src/main/ets/constants/BreakpointConstants'

export { UserAvatarNameItem } from './src/main/ets/model/UserAvatarNameItem'

export {
  AdaptiveAvoidAreaSnapshot,
  AdaptiveHeightBreakpoint,
  AdaptiveLayoutDecision,
  AdaptiveLayoutMode,
  AdaptiveLayoutProfile,
  AdaptiveRegionLayout,
  AdaptiveRegionRole,
  AdaptiveRegionSpec,
  AdaptiveWidthBreakpoint,
  AdaptiveWindowSnapshot
} from './src/main/ets/model/AdaptiveLayoutModel'

export {
  resolveAdaptiveLayout,
  resolveAdaptiveProfile,
  resolveHeightBreakpoint,
  resolveWidthBreakpoint
} from './src/main/ets/utils/AdaptiveLayoutPolicy'

export {
  AdaptiveWindowManager,
  AdaptiveWindowStateStore,
  adaptiveWindowManager
} from './src/main/ets/utils/AdaptiveWindowManager'

export { resolveAdaptiveDetailDialogWidth } from './src/main/ets/utils/AdaptiveDialogLayout'
export type { AdaptiveWindowListener } from './src/main/ets/utils/AdaptiveWindowManager'

export {
  resolveImageRotation,
  resolveImageRotationFromFile,
  readJpegOrientation,
  parseJpegOrientation,
  orientationNameToRotation,
  orientationToRotation
} from './src/main/ets/utils/ImageExifUtils'
