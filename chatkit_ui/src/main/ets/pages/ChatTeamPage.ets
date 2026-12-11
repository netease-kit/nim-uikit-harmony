/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { joinCollapsedMultiLineDraft, rebaseCollapsedAitToBody, resolveCollapsedMultiLineDraft } from '../common/MultiLineDraftUtils'
import deviceInfo from '@ohos.deviceInfo';
import {
  adaptiveWindowManager,
  AdaptiveWindowSnapshot,
  ContextActionTrigger,
  Logger,
  shouldCloseMouseSelectionOnCollapse,
  TOUCH_MENU_SETTLE_MS
, RouteNames } from '@nimkit/common';
import { ChatTeamInfo } from '../model/ChatTeamInfo';
import { NIMMessageInfo } from '../model/NIMMessageInfo';
import { MessageComponent } from '../view/MessageComponent';
import { MessageContextEvent } from '../view/MessageItemClick';
import { ChatTeamViewModel } from '../viewmodel/ChatTeamViewModel';
import { AitEditorSpan, InputStyleType, NEChatInputView } from '../view/ChatInputView';
import { MultiLineInputView } from '../view/MultiLineInputView';
import { NEChatEmojiView } from '../view/NEChatEmojiView';
import { NEEmojiManager, NEEmojiParseResult, NIMEmoticonType } from '../manager/NEEmojiManager';
import { NEChatMoreOperation } from '../view/ChatMoreOperationLayout';
import { NEChatMoreOperationData, NEChatMoreOperationType } from '../model/NEChatMoreOperationData';
import { AITranslateView } from '../view/ai/AITranslateView';
import { AISearchPanel } from '../aisearchkit/AISearchPanel';
import { AISearchSelectionState, getMultiLineAISearchText } from '../aisearchkit/AISearchMenuUtils';
import { NEAudioRecordView } from '../view/NEAudioRecordView';
import {
  DoubleAlertDialog,
  ImagesIndexModel,
  ImageViewDialog,
  MediaUtils,
  NavigationBackBuilder,
  NECommonUtils,
  NetworkBrokenBuilder,
  PermissionsUtils,
  VideoViewerDialog,
  CommonConstants
} from '@nimkit/common';
import { NECameraSelectView } from '../view/NECameraSelectView';
import { common } from '@kit.AbilityKit';
import { cameraPicker } from '@kit.CameraKit';
import { LengthMetrics, window } from '@kit.ArkUI';
import { NERectData } from '../model/NERectData';
import { MessageOperationView } from '../view/MessageOperationView';
import { MessageReactionPicker } from '../view/MessageReactionPicker';
import {
  canShowMessageReaction,
  computeReactionMenuY,
  shouldEnableReactionForSelection
} from '../utils/MessageReactionUtils';
import { createCollapsedChatInputLayout } from '../utils/ChatTeamMuteStateUtils';
import { TopMessageBar } from '../view/TopMessageBar';
import { MessageOperationItem, MessageOperationType } from '../model/MessageOperationItem';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { DeviceUtils } from '../common/DeviceUtils';
import {
  V2NIMMessage,
  V2NIMMessageAudioAttachment,
  V2NIMMessageLocationAttachment,
  V2NIMMessageSendingState,
  V2NIMMessageType
} from '@nimsdk/base';
import { havePermissionForTopSticky } from '../common/ChatUtils';
import { ChatConst } from '../constants/ChatConst';
import {
  ChatKitClient,
  ContactRepo,
  ConversationRepo,
  conversationSelectLimitCount,
  ConversationSelectParam,
  CustomMessageUtils,
  ErrorUtils,
  getMultiLineBody,
  getMultiLineTitle,
  AIUserManager,
  IMKitConfigCenter,
  isMultiLineMessage,
  MergedMessageAttachment,
  mergedMessageCustomType,
  mergedMessageLimitCount,
  mergedMessageMaxDepth,
  NEAIUserCache,
  parseMultiLineAttachment,
  singleMessageLimitCount,
  TeamMemberCache,
  TeamSettingParam,
  ChatRepo
} from '@nimkit/chatkit';
import { TeamExitDialogParam, TeamExitWarningDialog } from '../view/TeamExitWarningDialog';
import { AudioPlayerManager } from '../manager/AudioPlayerManager';
import { AudioRecordManager } from '../manager/AudioRecordManager';
import { ConversationSelectModel } from '@nimkit/chatkit';
import { ForwardMessageDialog } from '../view/ForwardMessageDialog';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import {
  contentOfMessage,
  downLoadAndOpenFile,
  getAitNodes,
  getMessageImageUrl,
  getMessageImageUrls,
  getMessageVideoRatio,
  getMessageVideoUrl,
  getReplyMessageTitle,
  parseMessageText
} from '../common/MessageHelper';
import {
  canShowAISearchForMessage,
  computeOperateViewHeightByCount,
  computeOperateViewWidthByCount,
  getOperateMenu,
  getSelectedTextOperateMenu,
  getTranslationOperateMenu,
  setupMoreOperationData
} from '../common/ChatUtils';
import { sceneMap } from '@kit.MapKit';
import { ChatMultiSelectView } from '../view/ChatMultiSelectView';
import { AitManager } from '../manager/ait/AitManager';
import { ChatAitNode } from '../model/ChatAitNode';
import { TextMessageDetailDialog } from '../view/TextMessageDetailDialog';
import { FraudTipView } from '../view/FraudTipView';
import { HashMap } from '@kit.ArkTS';
import { IsReceiveMsgOperation } from '../model/IsReceiveMsg';
import { shouldShowTopMessageBar } from '../utils/TopMessageBarUtils';
import { MessageTranslationService } from '../service/translation/MessageTranslationService';
import {
  collectRichInputTransferNodes,
  RichInputTransferNode,
  RichInputTransferNodeType,
  restoreMultiLineContent
} from '../common/InputTransferUtils';
import {
  clampPopupX,
  resolveChatBaseHeight,
  resolveChatPaneWidth,
  resolveReactionPickerLayout
} from '../common/ChatViewportPolicy';
import {
  AitInsertTarget,
  resolveAitCandidateByAccountId,
  resolveAvatarLongPressAitAccountId,
  resolveAvatarLongPressAitTarget
} from '../common/AitRoutingUtils';


// 长按松开后等这么久再还原整条选区，避免长按过程中反复重发
const SELECTION_RESTORE_DEBOUNCE_MS: number = 150
// 清空受控选区后隔一帧再重新下发整条选区
const SELECTION_RESTORE_DELAY_MS: number = 32
// 单次长按最多还原次数，防止系统持续回报局部范围时反复闪烁
const SELECTION_RESTORE_MAX_ATTEMPTS: number = 2

const IS_2IN1_DEVICE: boolean = deviceInfo.deviceType === '2in1'

@ComponentV2
export struct ChatTeamPage {
  pathStack: NavPathStack = new NavPathStack()
  @Local chatTeamInfo: ChatTeamInfo = new ChatTeamInfo('');
  chatViewModel: ChatTeamViewModel = new ChatTeamViewModel();
  // 底部扩展区域高度，默认为0
  @Local expandHeight: number = 0;
  @Local inputStyle: InputStyleType = InputStyleType.None;
  operationMoreDataList: Array<NEChatMoreOperationData> = Array();
  @Local showMultiSelect: boolean = false;
  @Local multiSelectCount: number = 0;
  @Local showTranslateView: boolean = false
  @Local translateResetKey: number = 0
  @Local hideInput: boolean = false;
  @Local shouldStopRecord: boolean = false;
  @Local scrollHeight: number = 0;
  @Local showOperationView: boolean = false;
  // 快捷评论面板：页面内渲染（与长按菜单同一套定位），不再使用弹窗
  @Local showReactionPickerPanel: boolean = false
  // 快捷评论面板宽度：窄分栏下按聊天栏宽度收窄，不能写死
  @Local reactionPickerWidthVp: number = ChatConst.reactionPickerWidth
  @Local reactionPickerMsg: NIMMessageInfo | undefined = undefined
  reactionPickerRect: NERectData = new NERectData();
  conversationId: string = '';
  // 长按操作弹窗的边距值
  operationViewMargin: number = 12;
  defaultInputViewHeight: number = 0;
  // 长按操作选中的消息
  @Local operationMsg: NIMMessageInfo | undefined = undefined;
  @Local translatedActionMsg: NIMMessageInfo | undefined = undefined;
  @Local translationOperationMode: boolean = false;
  @Local operationMenuItems: Array<MessageOperationItem> | undefined = undefined;
  @Local selectedOperationText: string = ''
  @Local showAISearchPanel: boolean = false
  @Local aiSearchKeyword: string = ''
  @Local aiSearchSelectionState: AISearchSelectionState = new AISearchSelectionState()
  @Local aiSearchSelectingMessageId: string = ''
  @Local replyMsg: NIMMessageInfo | undefined = undefined;
  // 撤回重编辑的富文本内容
  @Local revokeMultiLineContent: string = ''
  // 多行输入面板的标题和正文（用于撤回重编辑、模式切换传递内容）
  @Local multiLineTitle: string = ''
  @Local multiLineBody: string = ''
  @Local multiLineBodyNodes: RichInputTransferNode[] = []
  // 换行消息收起时记录的标题：用于把「收起后的草稿」和「手工输入的换行文本」区分开
  @Local collapsedMultiLineTitle: string = ''
  // 多行输入面板组件实例引用
  multiLineInputViewInstance?: MultiLineInputView = undefined
  textMessageDetailDialog: CustomDialogController | undefined = undefined;
  private closeTextMessageDetailDialog(): void {
    this.textMessageDetailDialog?.close()
  }
  operationRect: NERectData = new NERectData();
  private reactionAnchorTop: number = 0
  private reactionAnchorBottom: number = 0
  private reactionMenuItemCount: number = 0
  private reactionMenuPreferAbove: boolean = true
  @Local private reactionMenuExpanded: boolean = false
  private operationMenuPointerHovered: boolean = false
  private selectionInputIsMouse: boolean = false
  private selectionOpenedByLongPress: boolean = false
  private operationMenuOpenedAt: number = 0
  private restoreSelectionTimer: number = -1
  private restoreSelectionAttempts: number = 0
  private suppressCollapseClose: boolean = false

  @Monitor('showOperationView')
  onOperationViewVisibilityChange(): void {
    if (!this.showOperationView) {
      this.operationMenuPointerHovered = false
      this.reactionMenuExpanded = false
    }
  }
  screenHeight: number = 0;
  screenWidth: number = 0;
  screenOriginX: number = 0;
  // 页面实测宽度（分栏时等于整窗宽度）、聊天栏左边界
  measuredAreaWidth: number = 0;
  keyboardHeight: number = 0
  private readonly adaptiveWindowListener = (snapshot: AdaptiveWindowSnapshot): void => {
    const height = resolveChatBaseHeight(snapshot.heightVp, this.screenHeight)
    if (height !== this.screenHeight) {
      this.screenHeight = height
      this.computeScrollHeight()
    }
  }
  //导航栏高度，用于计算弹窗位置
  navBarHeight: number = 80;
  // 底部输入框以及固定按钮操作栏高度
  @Local bottomHeight: number = 105;
  @Local translatePanelHeight: number = 80
  @Local translateResult: string = ''
  @Local translateIsLoading: boolean = false
  @Local translateIsResultMode: boolean = false
  @Local translateInputText: string = ''
  bottomMargin: number = 100;
  bottomWithReplyHeight: number = 135;
  controller: RichEditorController = new RichEditorController()
  //@所在的span
  builderSpans: AitEditorSpan[] = [];
  // 接受消息标记
  msgSize: number = 0;
  // 列表滚动位置
  listScrollStartPosition: number = 0;
  listScrollEndPosition: number = 0;
  listScrollPositionReady: boolean = false;
  //首次加载数据滚动到底部
  firstLoadData: boolean = true;
  // 新增：是否处于底部
  @Local isAtBottom: boolean = true;
  // 新增：是否正在滚动到底部（用于处理连续收到消息的情况）
  isScrollingToBottom: boolean = false;
  // 新增：新消息计数
  @Local newMessageCount: number = 0;
  @Local newMessageMap: HashMap<string, V2NIMMessage> = new HashMap() // 和 newMessageCount 同步操作的，用于记录 newMessage 里面有的消息
  // 新增：是否显示滚动到新消息按钮
  @Local showScrollToNewMessageButton: boolean = false;
  // 新增：tipBannerArea 的高度（防诈条+断网条）
  @Local tipBannerHeight: number = 0;
  // 新增：转发弹窗是否打开（用于阻止键盘弹出时自动滚动到底部）
  isForwardDialogOpen: boolean = false;
  private pendingExpandPanelAfterKeyboardHide: boolean = false
  // 底部功能面板展开时按压消息列表：先只登记待收起，避免立刻改布局打断长按手势
  private pendingBottomPanelCollapse: boolean = false
  // 收起底部面板会改变列表高度并上报一次滚动，这次滚动不能关掉刚弹出的长按菜单
  private suppressScrollCloseForPanelCollapse: boolean = false
  // 键盘弹出时按压消息列表：同样先只登记待收键盘，避免按下瞬间改布局打断长按手势
  private pendingKeyboardCollapse: boolean = false
  private singleLineFocusTask: number = -1
  private multiLineFocusTask: number = -1
  private multiLineReplyAitTask: number = -1
  private translationFinishedListener: (messageClientId: string) => void = (messageClientId: string) => {
    this.handleTranslationFinished(messageClientId)
  }
  listScroller: Scroller = new Scroller();
  toScroll: boolean = false
  selectVideoView: CustomDialogController = new CustomDialogController({
    builder: NECameraSelectView({
      onTakePhotoFromCamera: () => {
        const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
        MediaUtils.showCameraPicker(context, cameraPicker.PickerMediaType.PHOTO).then((result) => {
          if (result.uri) {
            if (result.type === photoAccessHelper.PhotoType.IMAGE) {
              this.chatViewModel.sendImageMessage(result.uri)
            } else if (result.type === photoAccessHelper.PhotoType.VIDEO) {
              this.chatViewModel.sendVideoMessage(result.uri, result.duration, result.width, result.height)
            }
            // 发送图片/视频后滚动到最新消息
            this.scrollToNewMessage()
          }
        });
      },
      onTakeVideoFromCamera: () => {
        const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
        MediaUtils.showCameraPicker(context, cameraPicker.PickerMediaType.VIDEO).then(async (result) => {
          if (result.uri) {
            if (result.type === photoAccessHelper.PhotoType.IMAGE) {
              this.chatViewModel.sendImageMessage(result.uri)
            } else if (result.type === photoAccessHelper.PhotoType.VIDEO) {
              this.chatViewModel.sendVideoMessage(result.uri, result.duration, result.width, result.height)
            }
            // 发送图片/视频后滚动到最新消息
            this.scrollToNewMessage()
          }
        });
      }
    }),
    cornerRadius: 0,
    alignment: DialogAlignment.Bottom,
    backgroundColor: Color.Transparent,
    backgroundBlurStyle: BlurStyle.NONE,
    height: 140,
  })
  @Local imagesIndexModel?: ImagesIndexModel
  @Local currentImageIndex: number = 0
  imageViewerDialog: CustomDialogController = new CustomDialogController({
    builder: ImageViewDialog({
      imagesIndexModel: this.imagesIndexModel,
      onDialogClose: () => {
        this.chatViewModel.isPageVisible = true
      }
    }),
    cornerRadius: 0,
    alignment: DialogAlignment.Center,
    backgroundColor: Color.Black,
    backgroundBlurStyle: BlurStyle.NONE,
    height: '100%',
    width: '100%',
    customStyle: true,
    onWillDismiss: () => {
      this.chatViewModel.isPageVisible = true
    }
  })
  @Local videoFileUrl?: string
  @Local videoRatio?: number
  videoViewerDialog: CustomDialogController = new CustomDialogController({
    builder: VideoViewerDialog({
      videoUrl: this.videoFileUrl,
      videoRatio: this.videoRatio,
      onDialogClose: () => {
        this.chatViewModel.isPageVisible = true
      }
    }),
    cornerRadius: 0,
    alignment: DialogAlignment.Center,
    backgroundColor: Color.Black,
    backgroundBlurStyle: BlurStyle.NONE,
    height: '100%',
    width: '100%',
    customStyle: true,
    onWillDismiss: () => {
      this.chatViewModel.isPageVisible = true
    }
  })
  forwardMessages: V2NIMMessage[] = []
  forwardConversations: ConversationSelectModel[] = []
  currentConversationName?: string
  forwardType?: ResourceStr = $r('app.string.chat_operation_forward')
  forwardMessageDialog = new CustomDialogController({
    builder: ForwardMessageDialog({
      conversationList: this.forwardConversations,
      currentConversationName: this.currentConversationName,
      forwardType: this.forwardType,
      sendForwardMsg: (text: string | undefined) => {
        if (ErrorUtils.checkNetworkAndToast()) {
          this.chatViewModel.forwardMessage(this.forwardMessages, this.forwardConversations, text)
          this.showMultiSelect = false
          // 退出多选模式后，如果是多行输入模式，恢复 bottomHeight
          if (this.inputStyle === InputStyleType.Multiline) {
            this.bottomHeight = 0
          }
          // 只有当转发目标包含当前会话时，才滚动到最新消息
          const forwardToCurrentConversation: boolean = this.forwardConversations.some(
            (conv) => conv.conversationId === this.conversationId
          )
          if (forwardToCurrentConversation) {
            this.scrollToNewMessage()
          }
        }
      },
      onDialogClose: () => {
        this.isForwardDialogOpen = false
        this.chatViewModel.isPageVisible = true
      }
    }),
    cornerRadius: 14,
    backgroundColor: Color.White,
    height: 250,
    width: 276,
    onWillDismiss: () => {
      this.isForwardDialogOpen = false
      // 弹窗关闭后恢复页面可见状态（系统返回键/手势关闭时触发）
      this.chatViewModel.isPageVisible = true
    }
  })
  invalidForwardDialogSureAction?: () => void
  invalidForwardFailureDialog?: CustomDialogController = new CustomDialogController({
    builder: DoubleAlertDialog({
      title: $r('app.string.exception_description'),
      message: $r("app.string.multiForward_exist_invalid_fail"),
      sureAction: this.invalidForwardDialogSureAction
    }),
    cornerRadius: 14,
    backgroundColor: Color.White,
    height: 140,
    width: 270,
  })
  invalidForwardDepthDialog?: CustomDialogController = new CustomDialogController({
    builder: DoubleAlertDialog({
      title: $r('app.string.exception_description'),
      message: $r('app.string.multiForward_exist_invalid_depth'),
      sureAction: this.invalidForwardDialogSureAction
    }),
    cornerRadius: 14,
    backgroundColor: Color.White,
    height: 140,
    width: 270,
  })
  aitManager: AitManager = new AitManager()
  forwardMessageAction = (selectedList: ConversationSelectModel[]) => {
    if (this.operationMsg?.message) {
      this.forwardMessages = [this.operationMsg.message]
      this.forwardConversations = selectedList
      this.currentConversationName = this.chatTeamInfo.team?.name
      this.isForwardDialogOpen = true
      this.forwardMessageDialog.open()
    }
  }

  @Monitor("chatTeamInfo.isReceiveMsg")
  onReceiveMsg() {
    if (this.firstLoadData || this.chatTeamInfo.isReceiveMsg.yes) {
      // 检查是否在底部（需要考虑新增消息导致的 totalCount 变化）
      // 新增消息数量
      const newMsgCount = this.chatTeamInfo.isReceiveMsg.messages?.length ?? 0
      // 用收到消息前的 totalCount 来判断是否在底部
      const totalCountBeforeReceive = this.chatTeamInfo.msgList.totalCount() - newMsgCount
      const wasAtBottomBeforeReceive = this.listScrollEndPosition >= totalCountBeforeReceive - 1

      // is call message
      const isCallMessage: boolean = this.chatTeamInfo.isReceiveMsg.messages
        && this.chatTeamInfo.isReceiveMsg.messages.length > 0
        && this.chatTeamInfo.isReceiveMsg.messages[0].messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL

      if (this.firstLoadData) {
        // 首次加载直接滚动到底部
        this.isScrollingToBottom = true
        this.listScroller.scrollEdge(Edge.Bottom)
        this.clearNewMessageCount()
        this.showScrollToNewMessageButton = false
      } else if ((wasAtBottomBeforeReceive || this.isScrollingToBottom) &&
        (this.chatViewModel.isPageVisible || isCallMessage) &&
        !this.chatViewModel.hasNew) {
        // 如果在底部（或正在滚动到底部）且页面可见，且不是定位到历史消息状态，直接滚动到底部
        // 特例：如果是音视频产生的 Call 消息，也滚到最底部
        // 注意：hasNew 为 true 时表示当前显示的是历史消息（锚点消息定位），此时不应该自动滚动
        this.isScrollingToBottom = true
        this.listScroller.scrollEdge(Edge.Bottom)
        this.clearNewMessageCount()
        this.showScrollToNewMessageButton = false
      } else {
        // 如果不在底部或页面不可见，显示新消息按钮并增加计数
        if (this.chatTeamInfo.isReceiveMsg.operation === IsReceiveMsgOperation.DELETE) {
          // 删除操作需要减少计数
          this.subNewMessageCount()
        } else {
          // 新消息操作需要增加计数
          this.addNewMessageCount()
        }
        this.showScrollToNewMessageButton = true
      }

      this.chatTeamInfo.setReceiveMsg(false)
      this.firstLoadData = false;
    }
  }
  @Monitor("chatViewModel.needScrollToBottom")
  onNeedScrollToBottom() {
    if (!this.chatViewModel.needScrollToBottom) {
      return
    }
    // 历史锚点定位期间保持当前位置，避免异步附加数据触发滚底
    if (this.chatViewModel.hasNew) {
      this.chatViewModel.needScrollToBottom = false
      return
    }
    if (this.listScrollEndPosition >= this.chatTeamInfo.msgList.totalCount() - 1) {
      this.listScroller.scrollEdge(Edge.Bottom)
    }
    this.chatViewModel.needScrollToBottom = false;
  }

  @Monitor("chatViewModel.shouldShowTeamExitWarning")
  onGetTeamInfo() {
    if (this.chatViewModel.shouldShowTeamExitWarning) {
      TeamExitWarningDialog.show(this.getUIContext(), new TeamExitDialogParam(
        () => {
          ConversationRepo.deleteConversation(this.conversationId, true)
          TeamExitWarningDialog.close(this.getUIContext())
          // 关闭 @列表弹窗（如果打开的话）
          this.getUIContext().getHostContext()?.eventHub.emit('aitDialogClose')
          // 群失效后直接回到会话列表：清空详情栈，由壳层恢复右栏占位页。
          // 不能只弹一层——聊天页下面可能还压着群名片页、搜索页等入口页。
          this.pathStack.clear(false)
          this.getUIContext().getHostContext()?.eventHub.emit('teamExitResetDetail')
        }
      ))
    }
  }

  @Monitor("chatTeamInfo.scrollIndex")
  onScrollIndex() {
    if (this.chatTeamInfo.scrollIndex > -1) {
      this.toScroll = true
      const scrollAlign = this.chatTeamInfo.scrollIndexAlignStart ? ScrollAlign.START : ScrollAlign.CENTER
      this.listScroller.scrollToIndex(this.chatTeamInfo.scrollIndex, false, scrollAlign)
      this.chatViewModel.setAnchorMessage(undefined)
      this.chatTeamInfo.setScrollIndex(-1)
    }
  }

  private updateLastReadPositionByVisibleArea(): void {
    const totalCount = this.chatTeamInfo.msgList.totalCount()
    if (!this.listScrollPositionReady) {
      // 首次滚底完成后再消费入口，避免使用中间可见位置。
      if (totalCount <= 0 || this.listScrollEndPosition < totalCount - 1) {
        return
      }
      this.listScrollPositionReady = true
    }
    this.chatViewModel.updateLastReadPosition(this.listScrollStartPosition, this.listScrollEndPosition)
  }

  @Monitor("chatViewModel.anchorMsg")
  onAnchorMsg() {
    if (this.chatViewModel.anchorMsg) {
        this.chatViewModel.loadAnchorMsg(this.chatViewModel.anchorMsg)
    }
  }

  @Monitor("chatViewModel.isMuteModel")
  onMuteModel() {
    if (this.chatViewModel.isMuteModel) {
      if (this.inputStyle === InputStyleType.Record || this.hideInput) {
        AudioRecordManager.instance.setCancelled(true)
      }
      this.clearInput(true)
      this.resetMultiLineDraft()
      this.aitManager.cleanAit()
      this.builderSpans.splice(0, this.builderSpans.length)
      this.controller.stopEditing()
      const collapsedLayout = createCollapsedChatInputLayout(this.getSingleLineInputHeight())
      this.pendingExpandPanelAfterKeyboardHide = collapsedLayout.pendingExpandPanelAfterKeyboardHide
      this.hideInput = collapsedLayout.hideInput
      this.shouldStopRecord = collapsedLayout.shouldStopRecord
      this.expandHeight = collapsedLayout.expandHeight
      this.inputStyle = InputStyleType.None
      this.bottomHeight = collapsedLayout.bottomHeight
      this.computeScrollHeight()
    } else {
      this.shouldStopRecord = false
    }
  }

  @Monitor("chatViewModel.selectMsgCount")
  onSelectMsg() {
    this.multiSelectCount = this.chatViewModel.getSelectMessageSize()
  }

  @Monitor("expandHeight")
  onExpandInputView() {
    if (this.expandHeight > 10) {
      // 如果转发弹窗打开，跳过滚动到底部
      if (this.isForwardDialogOpen) {
        return
      }
      // 如果页面不可见，跳过滚动操作（避免在其他页面输入时影响聊天页）
      if (!this.chatViewModel.isPageVisible) {
        return
      }
      // 如果是定位消息状态，收到键盘展开重新切换最新消息
      if (this.chatViewModel.hasNew) {
        this.chatViewModel.reloadMessageList()
      } else {
        this.listScroller.scrollEdge(Edge.Bottom)
      }
    }
  }


  /**
   * 检查是否在底部
   */
  checkIfAtBottom() {
    const totalCount = this.chatTeamInfo.msgList.totalCount()
    const wasAtBottom = this.isAtBottom
    this.isAtBottom = this.listScrollEndPosition >= totalCount - 1

    // 特殊处理：当消息列表不满屏时（所有消息都可见），不应该显示新消息提示
    // 判断依据：如果 listScrollStartPosition 为 0 且 listScrollEndPosition >= totalCount - 1，
    // 说明所有消息都在可见范围内，不需要滚动
    const isListFullyVisible = this.listScrollStartPosition === 0 && this.listScrollEndPosition >= totalCount - 1
    if (isListFullyVisible) {
      // 内容不满一屏时列表滚不动，上拉回调不会触发，这里主动往前补一页
      this.chatViewModel.prefetchHistoryIfViewportVisible()
    }

    if (isListFullyVisible && this.newMessageCount > 0) {
      // 所有消息都可见，清除新消息提示
      this.clearNewMessageCount()
      this.showScrollToNewMessageButton = false
    } else if (!wasAtBottom && this.isAtBottom) {
      // 重置新消息计数和按钮状态，相当于手动触发 scrollToNewMessage 的重置逻辑
      this.clearNewMessageCount()
      this.showScrollToNewMessageButton = false
    } else if (wasAtBottom && this.isAtBottom && this.newMessageCount > 0) {
      // 如果有一直在底下的动作，并且还没有处理掉 newMessageCount，需要兜底处理
      this.clearNewMessageCount()
      this.showScrollToNewMessageButton = false
    } else if (this.isAtBottom && this.newMessageCount === 1) {
      // 特殊处理：当只有 1 条新消息且已经在底部时，也需要清理
      // 场景：用户离开前在底部，回来后收到 1 条新消息，此时下沿正好指向新消息
      this.clearNewMessageCount()
      this.showScrollToNewMessageButton = false
    } else if (!this.isAtBottom && this.newMessageCount === 0) {
      // 额外逻辑：如果不在底部且没有新消息计数，则显示"回到底部"按钮
      this.showScrollToNewMessageButton = true
    } else if (this.isAtBottom && this.newMessageCount === 0) {
      // 如果在底部且没有新消息，隐藏按钮
      this.showScrollToNewMessageButton = false
    }
  }

  /**
   * 滚动到新消息
   */
  scrollToNewMessage() {
    // 如果 hasNew 为 true，说明当前显示的不是完整消息历史，需要刷新数据
    if (this.chatViewModel.hasNew) {
      // 重新加载消息列表，相当于重新进入页面
      this.chatViewModel.reloadMessageList()
    } else {
      // 正常情况下直接滚动到底部
      this.listScroller.scrollEdge(Edge.Bottom)
    }
    // 重置状态
    this.clearNewMessageCount()
    this.showScrollToNewMessageButton = false
    this.isAtBottom = true
  }

  private handleTranslationFinished(messageClientId: string): void {
    const allMessages = this.chatTeamInfo?.msgList.getMessageList() ?? []
    const lastMessage = allMessages[allMessages.length - 1]
    if (!lastMessage || lastMessage.message.messageClientId !== messageClientId) {
      return
    }
    if (!this.isAtBottom || this.isForwardDialogOpen || !this.chatViewModel.isPageVisible) {
      return
    }
    setTimeout(() => {
      if (this.chatViewModel.hasNew) {
        this.chatViewModel.reloadMessageList()
      } else {
        this.scrollToNewMessage()
      }
    }, 20)
  }

  /**
   * 从多行输入面板发送消息
   * 已移至 MultiLineInputView 组件内部处理
   */

  // 窗口软键盘监听：保存引用，页面销毁时必须注销，否则每进一次页面就在窗口级单例上多挂一份
  private avoidAreaWindow?: window.Window = undefined
  private readonly avoidAreaListener = (data: window.AvoidAreaOptions): void => {
    if (data.type == window.AvoidAreaType.TYPE_KEYBOARD) {
      const nextKeyboardHeight = px2vp(data.area.bottomRect.height);
      // 键盘收起是长按消息的连带结果，不能顺手把刚弹出的操作菜单一起关掉
      if (nextKeyboardHeight > 10) {
        this.showOperationView = false
      }
      this.keyboardHeight = nextKeyboardHeight;
      // 如果是定位消息状态，收到键盘展开重新切换最新消息
      if (this.keyboardHeight > 10 && this.chatViewModel.hasNew) {
        this.chatViewModel.reloadMessageList()
      }
      this.computeScrollHeight()
      return;
    }
  }

  aboutToAppear(): void {
    adaptiveWindowManager.state.subscribe(this.adaptiveWindowListener)
    NEEmojiManager.instance.setup()
    DeviceUtils.rootDirPath = getContext(this).filesDir
    this.operationMoreDataList = setupMoreOperationData(false)
    MessageTranslationService.instance.addTranslationFinishedListener(this.translationFinishedListener)
    window.getLastWindow(getContext(this)).then(currentWindow => {
      this.avoidAreaWindow = currentWindow
      let property = currentWindow.getWindowProperties();
      // 初始化窗口高度
      let avoidArea = currentWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD);
      this.screenHeight = px2vp(property.windowRect.height);
      this.screenWidth = px2vp(property.windowRect.width);
      DeviceUtils.windowPXWidth = property.windowRect.width;
      DeviceUtils.windowPXHeight = property.windowRect.height;
      this.scrollHeight =
    px2vp(property.windowRect.height - avoidArea.bottomRect.height) - this.bottomHeight;
      this.defaultInputViewHeight = this.scrollHeight;
      // 监听软键盘的隐藏和显示
      currentWindow.on('avoidAreaChange', this.avoidAreaListener)
    })
  }

  computeScrollHeight() {
    const translateHeight = this.getTranslatePanelHeight()
    if ((this.inputStyle === InputStyleType.Emoji || this.inputStyle === InputStyleType.Record ||
      this.inputStyle === InputStyleType.More) && this.keyboardHeight <= 0) {
      this.pendingExpandPanelAfterKeyboardHide = false
      this.scrollHeight = this.screenHeight - this.keyboardHeight - this.bottomHeight - this.expandHeight - translateHeight
    } else if (this.inputStyle === InputStyleType.Multiline) {
      // 多行模式：bottomHeight = 0，需要考虑 expandHeight
      this.scrollHeight = this.screenHeight - this.keyboardHeight - this.expandHeight - translateHeight
      // 键盘弹出时滚动到底部
      if (this.keyboardHeight > 10) {
        setTimeout(() => {
          if (!this.isForwardDialogOpen && this.chatViewModel.isPageVisible) {
            this.listScroller.scrollEdge(Edge.Bottom)
          }
        }, 20)
      }
    } else {
      this.scrollHeight = this.screenHeight - this.keyboardHeight - this.bottomHeight - translateHeight
      if (this.keyboardHeight > 10) {
        if (!this.pendingExpandPanelAfterKeyboardHide) {
          this.expandHeight = 0
          this.inputStyle = InputStyleType.None;
        }
        setTimeout(() => {
          // 如果转发弹窗打开或页面不可见，跳过滚动到底部
          if (!this.isForwardDialogOpen && this.chatViewModel.isPageVisible) {
            // 延迟执行滚动，确保列表高度更新完成后再滚动到底部
            this.listScroller.scrollEdge(Edge.Bottom)
          }
        }, 20)
      }
    }
  }

  private getTranslatePanelHeight(): number {
    return this.showTranslateView && !this.showMultiSelect ? this.translatePanelHeight : 0
  }

  /**
   * 底部功能面板展开时按压消息列表，先只登记「待收起」。
   * 若在按下的瞬间就收起面板，列表高度变化会打断正在识别的长按手势，
   * 表现为面板收起了但长按菜单弹不出来。
   */
  private markBottomPanelCollapsePending(): void {
    this.pendingBottomPanelCollapse = this.inputStyle !== InputStyleType.None
  }

  /**
   * 抬手时才真正收起面板，覆盖「面板展开时点一下列表收起」的场景；
   * 长按命中时由长按回调提前收起。
   */
  private collapseBottomPanelIfPending(keepMenuOnScroll: boolean = false): void {
    if (!this.pendingBottomPanelCollapse) {
      return
    }
    this.pendingBottomPanelCollapse = false
    this.suppressScrollCloseForPanelCollapse = keepMenuOnScroll
    this.collapseBottomPanel()
  }

  /**
   * 面板收起引起的滚动不算用户滚动：消费掉标记，让刚弹出的长按菜单保持展示。
   */
  private consumePanelCollapseScroll(): boolean {
    if (!this.suppressScrollCloseForPanelCollapse) {
      return false
    }
    this.suppressScrollCloseForPanelCollapse = false
    return true
  }

  private markKeyboardCollapsePending(): void {
    this.pendingKeyboardCollapse = this.keyboardHeight > 0
  }

  /**
   * 长按命中或抬手时，把按下时登记的面板收起 / 键盘收起一次性做掉。
   * protectMenu 为 true 时忽略这次布局变化引起的滚动，避免刚弹出的长按菜单被关掉。
   */
  private flushPressLayoutCollapse(protectMenu: boolean): void {
    this.collapseBottomPanelIfPending(protectMenu)
    if (!this.pendingKeyboardCollapse) {
      return
    }
    this.pendingKeyboardCollapse = false
    if (protectMenu) {
      this.suppressScrollCloseForPanelCollapse = true
    }
    this.getUIContext().getFocusController().clearFocus()
  }

  private collapseBottomPanel(): void {
    this.bottomHeight = this.getSingleLineInputHeight()
    this.expandHeight = 0
    this.inputStyle = InputStyleType.None
    this.computeScrollHeight()
  }

  private getChatInputContainerHeight(): number {
    if (this.showTranslateView && !this.showMultiSelect) {
      return this.bottomHeight + this.translatePanelHeight
    }
    return this.bottomHeight
  }

  private getSingleLineInputHeight(): number {
    return this.replyMsg ? this.bottomWithReplyHeight : 105
  }

  private getInputExpandContainerHeight(): number {
    return this.expandHeight
  }

  /**
   * 换行消息收起后在单行编辑器里是「标题\n正文」；发送时它仍是普通文本消息（历史行为，保持不变）。
   * 翻译只取正文，标题原样保留。
   */
  private getTranslateInputText(): string {
    if (this.inputStyle === InputStyleType.Multiline) {
      return this.multiLineInputViewInstance?.getMultiLineBodyText() ?? this.multiLineBody
    }
    const draft = resolveCollapsedMultiLineDraft(this.getMessageText(), this.collapsedMultiLineTitle)
    return draft.body
  }

  private syncTranslateInputText() {
    this.translateInputText = this.getTranslateInputText()
  }

  /**
   * 翻译结果只替换正文，标题按原样拼回，保留「标题 + 正文」的形态。
   */
  private setTranslateInputText(text: string) {
    if (this.inputStyle === InputStyleType.Multiline) {
      this.multiLineInputViewInstance?.setBodyText(text)
      this.multiLineBody = text
      this.multiLineBodyNodes = []
      this.aitManager.cleanAit()
      return
    }
    const draft = resolveCollapsedMultiLineDraft(this.getMessageText(), this.collapsedMultiLineTitle)
    const nextText = draft.isDraft ? joinCollapsedMultiLineDraft(draft.title, text) : text
    this.controller.deleteSpans()
    this.builderSpans.splice(0, this.builderSpans.length)
    this.aitManager.cleanAit()
    if (nextText.length > 0) {
      this.controller.addTextSpan(nextText, { offset: 0 })
    }
  }

  private showAITranslateView() {
    if (!IMKitConfigCenter.enableAI || !AIUserManager.getAITranslateUser()) {
      return
    }
    this.showTranslateView = true
    if (this.inputStyle === InputStyleType.More) {
      this.inputStyle = InputStyleType.None
      this.expandHeight = 0
    }
    this.computeScrollHeight()
  }

  private hideAITranslateView() {
    this.showTranslateView = false
    this.clearAITranslateState()
    this.computeScrollHeight()
  }

  private resetAITranslateView() {
    if (this.showTranslateView) {
      this.translateResetKey += 1
    }
    this.clearAITranslateState()
  }

  private clearAITranslateState() {
    this.translateResult = ''
    this.translateIsLoading = false
    this.translateIsResultMode = false
  }

  private getAIChatUsers() {
    return IMKitConfigCenter.enableAI ? AIUserManager.getAIChatUserList() : []
  }

  private canAitAIUser(): boolean {
    return IMKitConfigCenter.enableAI && this.getAIChatUsers().length > 0
  }

  private getAitPushList(): string[] | undefined {
    return this.aitManager.getPushList()
  }

  private getFirstAitAIUserAccount(): string | undefined {
    if (!IMKitConfigCenter.enableAI) {
      return undefined
    }
    return this.aitManager.getFirstAccount(NEAIUserCache.getAIUserList().map(aiUser => aiUser.accountId))
  }

  /**
   * 菜单可见时（存在选中片段或整条消息）响应 Ctrl+C，复制内容与菜单"复制"完全一致。
   * 快捷键绑定在操作菜单容器上，菜单关闭后不再拦截按键，输入框内的 Ctrl+C 仍走系统原生复制。
   */
  private copyOperationText(): void {
    const copyText = this.getOperationText()
    if (copyText.length === 0) {
      return
    }
    const pasteboardData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, copyText)
    pasteboard.getSystemPasteboard().setDataSync(pasteboardData)
    NECommonUtils.showToast($r('app.string.chat_message_copy_success_tips'))
  }

  private getOperationText(): string {
    if (!this.operationMsg) {
      return ''
    }
    if (this.selectedOperationText.length > 0) {
      return this.selectedOperationText
    }
    if (this.translationOperationMode) {
      return MessageTranslationService.instance.getTranslatedDisplayText(this.operationMsg)
    }
    if (this.operationMsg.isMultiLineMsg) {
      const title = getMultiLineTitle(this.operationMsg.message)
      const body = getMultiLineBody(this.operationMsg.message)
      return title && body ? `${title}\n${body}` : (title || body)
    }
    return this.operationMsg.message.text ?? ''
  }

  private getAISearchOperationText(): string {
    if (!this.operationMsg) {
      return ''
    }
    if (this.selectedOperationText.length > 0) {
      return this.selectedOperationText
    }
    if (this.translationOperationMode) {
      return MessageTranslationService.instance.getTranslatedDisplayText(this.operationMsg)
    }
    if (this.operationMsg.isMultiLineMsg) {
      return getMultiLineAISearchText(getMultiLineBody(this.operationMsg.message))
    }
    return this.operationMsg.message.text ?? ''
  }

  private getMessageAISearchText(msg: NIMMessageInfo | undefined): string {
    if (!msg) {
      return ''
    }
    if (msg.isMultiLineMsg) {
      return getMultiLineAISearchText(getMultiLineBody(msg.message))
    }
    if (msg.getMessageType() === V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
      return msg.message.text ?? ''
    }
    return ''
  }

  private getSelectionOperationMenuItems(): MessageOperationItem[] {
    if (this.translationOperationMode && this.aiSearchSelectionState.isAllSelected()) {
      return getTranslationOperateMenu()
    }
    if (this.translationOperationMode) {
      // Hide AI search for translated text
      return getSelectedTextOperateMenu(this.aiSearchSelectionState.selectedText(), false)
    }
    if (!this.aiSearchSelectionState.active || this.aiSearchSelectionState.isAllSelected()) {
      return getOperateMenu(this.operationMsg, this.chatViewModel.topMessage)
    }
    return getSelectedTextOperateMenu(this.aiSearchSelectionState.selectedText())
  }

  private updateSelectionOperationMenu(): void {
    if (!this.aiSearchSelectionState.active) {
      return
    }
    this.selectedOperationText = this.aiSearchSelectionState.isAllSelected() ? '' :
    this.aiSearchSelectionState.selectedText()
    this.operationMenuItems = this.getSelectionOperationMenuItems()
    const itemCount = this.operationMenuItems.length
    const showReaction = this.operationMsg !== undefined
      && this.chatViewModel.isMessageReactionEnabled()
      && shouldEnableReactionForSelection(this.aiSearchSelectionState.active, this.aiSearchSelectionState.isAllSelected(), this.translationOperationMode)
      && canShowMessageReaction(this.operationMsg.message, this.operationMsg.isRevokeMsg)
    if (!showReaction) {
      this.reactionMenuExpanded = false
    }
    const opMenuWidth = showReaction ? 320 : computeOperateViewWidthByCount(itemCount)
    const opMenuHeight = computeOperateViewHeightByCount(itemCount) + (showReaction ? 51 : 0)
    this.operationRect.x = clampPopupX(
      this.aiSearchSelectionState.rectX - this.screenOriginX +
        (this.aiSearchSelectionState.rectWidth - opMenuWidth) / 2,
      opMenuWidth,
      this.currentPaneWidth(),
      this.operationViewMargin
    )
    if (showReaction) {
      this.reactionAnchorTop = this.aiSearchSelectionState.rectY
      this.reactionAnchorBottom = this.aiSearchSelectionState.rectY + this.aiSearchSelectionState.rectHeight
      this.reactionMenuItemCount = itemCount
      this.reactionMenuPreferAbove = true
      this.operationRect.y = computeReactionMenuY(this.reactionAnchorTop, this.reactionAnchorBottom,
        opMenuHeight, this.scrollHeight, this.bottomHeight, this.operationViewMargin, true)
    } else {
      this.operationRect.y = this.aiSearchSelectionState.rectY - opMenuHeight - this.operationViewMargin
      if (this.operationRect.y < 0) {
        this.operationRect.y = this.aiSearchSelectionState.rectY + this.aiSearchSelectionState.rectHeight +
          this.operationViewMargin
      }
    }
    this.showOperationView = itemCount > 0 || showReaction
  }

  /**
   * 「+」入口：在页面内渲染快捷评论面板。
   * x 用与长按菜单完全相同的 clampPopupX（同一函数、同一 margin、同一基准：消息气泡矩形）；
   * y 贴在「+」号上方，与原来的弹窗位置一致。
   */
  private openReactionPickerForMessage(message: NIMMessageInfo, anchor: NERectData): void {
    if (!canShowMessageReaction(message.message, message.isRevokeMsg)) {
      return
    }
    // 基准是聊天栏而不是整窗：分栏/折叠分屏下整窗含左侧会话栏，用整窗会把面板推出右栏。
    // 聊天栏里放得下时面板跟着「+」的位置走，只有会溢出时才退回聊天栏内居中。
    const paneWidth = this.currentPaneWidth()
    // anchor 是整窗坐标，换算成聊天栏内坐标
    const anchorCenterX = anchor.x + anchor.width / 2 - this.screenOriginX
    const pickerLayout = resolveReactionPickerLayout(paneWidth, ChatConst.reactionPickerWidth,
      this.operationViewMargin, anchorCenterX)
    this.reactionPickerWidthVp = pickerLayout.widthVp
    this.reactionPickerRect.x = pickerLayout.xVp
    const anchorTopInPage = anchor.y - this.navBarHeight
    const preferredY = anchorTopInPage - ChatConst.reactionPickerHeight - ChatConst.reactionPickerGap
    this.reactionPickerRect.y = Math.max(this.operationViewMargin, preferredY)
    this.reactionPickerMsg = message
    this.showReactionPickerPanel = true
  }

  /**
   * 聊天栏实际可用宽度：分栏时窗口宽度减去聊天栏左边界；单屏时与窗口宽度一致。
   */
  private currentPaneWidth(): number {
    return resolveChatPaneWidth(this.screenWidth, this.screenOriginX, this.measuredAreaWidth)
  }

  private closeReactionPickerPanel(): void {
    this.showReactionPickerPanel = false
    this.reactionPickerMsg = undefined
  }

  private onReactionPickerSelect(index: number): void {
    const message = this.reactionPickerMsg
    this.closeReactionPickerPanel()
    if (message !== undefined) {
      this.chatViewModel.toggleQuickComment(message, index)
    }
  }

  private updateReactionMenuPosition(expanded: boolean): void {
    this.reactionMenuExpanded = expanded
    const operationHeight = computeOperateViewHeightByCount(this.reactionMenuItemCount)
    const menuHeight = expanded ? Math.max(operationHeight, 251) : operationHeight + 51
    this.operationRect.y = computeReactionMenuY(this.reactionAnchorTop, this.reactionAnchorBottom,
      menuHeight, this.scrollHeight, this.bottomHeight, this.operationViewMargin, this.reactionMenuPreferAbove)
  }

  private closeAISearchSelection(): void {
    this.aiSearchSelectionState.close()
    this.aiSearchSelectingMessageId = ''
    this.selectionInputIsMouse = false
    this.selectionOpenedByLongPress = false
    this.cancelWholeTextRestore()
  }

  private clearOperationMenuIfMatch(messageClientId?: string): void {
    if (!messageClientId ||
      (this.operationMsg?.getMessageClientId() !== messageClientId &&
        this.aiSearchSelectingMessageId !== messageClientId)) {
      return
    }
    this.showOperationView = false
    this.operationMsg = undefined
    this.translatedActionMsg = undefined
    this.translationOperationMode = false
    this.operationMenuItems = undefined
    this.selectedOperationText = ''
    this.closeAISearchSelection()
  }

  private openAISearchSelection(event: MessageContextEvent, msg: NIMMessageInfo | undefined): boolean {
    if (!canShowAISearchForMessage(msg)) {
      return false
    }
    const text = this.getMessageAISearchText(msg).trim()
    Logger.info('ChatKitUI', `[AISearchMarkdownSelect] Team openAISearchSelection msgId=${msg?.getMessageClientId()} textLength=${text.length} type=${msg?.getMessageType()} aiResponse=${msg?.isAIResponseMsg()} aiStream=${msg?.isAiStreamMessage()}`)
    return this.openTextSelection(event, msg, text, false)
  }

  private openTranslationSelection(event: MessageContextEvent, msg: NIMMessageInfo | undefined): boolean {
    const text = msg ? MessageTranslationService.instance.getTranslatedDisplayText(msg).trim() : ''
    return this.openTextSelection(event, msg, text, true)
  }

  private openTextSelection(event: MessageContextEvent, msg: NIMMessageInfo | undefined, text: string,
    isTranslation: boolean): boolean {
    Logger.info('ChatKitUI', `[AISearchMarkdownSelect] Team openTextSelection msgId=${msg?.getMessageClientId()} textLength=${text.length} isTranslation=${isTranslation} hasX=${event.target.area.globalPosition.x !== undefined} hasY=${event.target.area.globalPosition.y !== undefined}`)
    if (text.length === 0 || event.target.area.globalPosition.x === undefined ||
      event.target.area.globalPosition.y === undefined) {
      this.closeAISearchSelection()
      Logger.info('ChatKitUI', `[AISearchMarkdownSelect] Team openTextSelection close msgId=${msg?.getMessageClientId()}`)
      return false
    }
    this.aiSearchSelectionState.open(text,
      Number(event.target.area.globalPosition.x),
      Number(event.target.area.globalPosition.y) - this.navBarHeight,
      Number(event.target.area.width),
      Number(event.target.area.height))
    this.operationMsg = msg
    this.translatedActionMsg = isTranslation ? msg : undefined
    this.translationOperationMode = isTranslation
    this.aiSearchSelectingMessageId = msg?.getMessageClientId() ?? ''
    this.selectedOperationText = ''
    this.operationMenuItems = this.getSelectionOperationMenuItems()
    this.updateSelectionOperationMenu()
    this.operationMenuOpenedAt = Date.now()
    this.restoreSelectionAttempts = 0
    Logger.info('ChatKitUI', `[AISearchMarkdownSelect] Team setSelectingMessageId id=${this.aiSearchSelectingMessageId}`)
    Logger.info('ChatKitUI', `[AISearchMarkdownSelect] Team openTextSelection opened msgId=${msg?.getMessageClientId()} active=${this.aiSearchSelectionState.active} rect=${this.aiSearchSelectionState.rectX},${this.aiSearchSelectionState.rectY},${this.aiSearchSelectionState.rectWidth},${this.aiSearchSelectionState.rectHeight}`)
    return true
  }

  private resolveContextTouchX(event: MessageContextEvent): number | undefined {
    const fingers = (event as GestureEvent).fingerList
    if (fingers !== undefined && fingers.length > 0) {
      const x = Number(fingers[0].globalX)
      if (x > 0) {
        return x
      }
    }
    return undefined
  }

  private showOperationMenu(event: MessageContextEvent, msg: NIMMessageInfo | undefined,
    operationItems?: Array<MessageOperationItem>, selectedText: string = ''): void {
    this.reactionMenuExpanded = false
    if (selectedText.length === 0) {
      this.closeAISearchSelection()
    }
    this.operationMsg = msg
    this.translationOperationMode = false
    this.operationMenuItems = operationItems
    this.selectedOperationText = selectedText
    const itemCount = operationItems ? operationItems.length : getOperateMenu(msg, this.chatViewModel.topMessage).length
    const showReaction = selectedText.length === 0 && msg !== undefined &&
      this.chatViewModel.isMessageReactionEnabled() &&
      canShowMessageReaction(msg.message, msg.isRevokeMsg)
    let opMenuWidth = showReaction ? 320 : computeOperateViewWidthByCount(itemCount)
    let opMenuHeight = computeOperateViewHeightByCount(itemCount) + (showReaction ? 51 : 0)
    let marginSize = this.operationViewMargin
    if (event.target.area.position.x !== undefined) {
      // 横向锚点：优先用触摸点，其次才退回整行中心。
      // 原来按"整行居中"算（整行宽 - 菜单宽)/2，右侧自己发的消息会被摆到聊天栏中间偏左，
      // 离消息很远；改成与快捷评论面板同一规则——以手指位置为基准居中，越界只贴边。
      const touchedGlobalX = this.resolveContextTouchX(event)
      const anchorCenterX = touchedGlobalX !== undefined
        ? touchedGlobalX - this.screenOriginX
        : Number(event.target.area.globalPosition.x) - this.screenOriginX + Number(event.target.area.width) / 2
      let xPoint = clampPopupX(anchorCenterX - opMenuWidth / 2, opMenuWidth, this.currentPaneWidth(), marginSize)
      this.operationRect.x = xPoint;
    }
    if (event.target.area.position.y !== undefined) {
      this.reactionAnchorTop = Number(event.target.area.globalPosition.y) - this.navBarHeight
      this.reactionAnchorBottom = this.reactionAnchorTop + Number(event.target.area.height)
      this.reactionMenuItemCount = itemCount
      if (showReaction) {
        this.reactionMenuPreferAbove = true
        this.operationRect.y = computeReactionMenuY(this.reactionAnchorTop, this.reactionAnchorBottom,
          opMenuHeight, this.scrollHeight, this.bottomHeight, marginSize, true)
      } else {
        let yPoint = this.reactionAnchorBottom
        if (yPoint + opMenuHeight + marginSize + this.bottomHeight > this.scrollHeight) {
          yPoint = this.reactionAnchorTop - opMenuHeight - marginSize
        }
        if (yPoint < 0) {
          yPoint = this.scrollHeight / 2
        }
        this.operationRect.y = yPoint
      }
    }
    this.showOperationView = itemCount > 0 || showReaction
  }

  private handleMessageContextAction(event: MessageContextEvent, msg: NIMMessageInfo | undefined,
    trigger: ContextActionTrigger): void {
    if (this.showMultiSelect || msg?.isRevokeMsg || msg?.isAIStreamInProgress()) {
      return
    }
    // 长按已识别成功，此时再收起底部面板：菜单位置按收起后的输入区计算，也不会再打断手势
    this.flushPressLayoutCollapse(true)
    this.selectionInputIsMouse = this.isMouseSource(event, trigger)
    this.selectionOpenedByLongPress = this.selectionInputIsMouse &&
      trigger === ContextActionTrigger.TOUCH_LONG_PRESS
    // 2in1 上触屏长按不做文本选区：系统选区层会吞掉后续触屏事件，导致自绘操作菜单点不动。
    // 鼠标长按/右键维持原样（整条选区 + 复制/AI划词搜），手机与折叠屏也不受影响。
    if (IS_2IN1_DEVICE && trigger === ContextActionTrigger.TOUCH_LONG_PRESS && !this.selectionInputIsMouse) {
      this.showOperationMenu(event, msg, getOperateMenu(msg, this.chatViewModel.topMessage))
      return
    }
    // 长按与右键统一以整条消息重新打开，丢弃此前的框选范围；框选范围由消息文本组件单独上报
    if (this.openAISearchSelection(event, msg)) {
      return
    }
    this.showOperationMenu(event, msg, getOperateMenu(msg, this.chatViewModel.topMessage))
  }

  private handleTranslationContextAction(event: MessageContextEvent, msg: NIMMessageInfo | undefined,
    trigger: ContextActionTrigger): void {
    if (!msg) {
      return
    }
    this.flushPressLayoutCollapse(true)
    this.selectionInputIsMouse = this.isMouseSource(event, trigger)
    this.selectionOpenedByLongPress = this.selectionInputIsMouse &&
      trigger === ContextActionTrigger.TOUCH_LONG_PRESS
    // 2in1 上触屏长按不做文本选区：系统选区层会吞掉后续触屏事件，导致翻译操作菜单（复制/转发/隐藏）点不动，
    // 处理方式与 OMIM-73493 一致；鼠标长按/右键仍走原选区路径。
    if (IS_2IN1_DEVICE && trigger === ContextActionTrigger.TOUCH_LONG_PRESS && !this.selectionInputIsMouse) {
      Logger.info('ChatKitUI', `[DIAG73518] 2in1 touch long press on translation: no selection, show menu directly`)
      this.operationMsg = msg
      this.translatedActionMsg = msg
      this.translationOperationMode = true
      this.operationMenuItems = getTranslationOperateMenu()
      this.showOperationMenu(event, msg, this.operationMenuItems)
      return
    }
    if (this.openTranslationSelection(event, msg)) {
      return
    }
    this.operationMsg = msg
    this.translatedActionMsg = msg
    this.translationOperationMode = true
    this.operationMenuItems = getTranslationOperateMenu()
    this.showOperationMenu(event, msg, this.operationMenuItems)
    this.translationOperationMode = true
  }

  private isMouseSource(event: MessageContextEvent, trigger: ContextActionTrigger): boolean {
    return trigger === ContextActionTrigger.MOUSE_RIGHT_CLICK || event.source === SourceType.Mouse ||
      event.sourceTool === SourceTool.MOUSE || event.sourceTool === SourceTool.TOUCHPAD
  }
  private isWholeTextRange(start: number, end: number): boolean {
    return start <= 0 && end >= this.aiSearchSelectionState.text.length
  }

  private cancelWholeTextRestore(): void {
    if (this.restoreSelectionTimer !== -1) {
      clearTimeout(this.restoreSelectionTimer)
      this.restoreSelectionTimer = -1
    }
    this.restoreSelectionAttempts = 0
    this.suppressCollapseClose = false
  }

  /**
   * 鼠标长按会把受控选区调整到按压位置。等长按结束后清空一次受控选区，再重新下发整条选区，
   * 让高亮最终停在整条消息文字上。仅在鼠标来源时使用，触屏路径不经过这里。
   */
  private scheduleWholeTextRestore(msg: NIMMessageInfo | undefined): void {
    const messageClientId = msg?.getMessageClientId() ?? ''
    if (messageClientId.length === 0 || this.restoreSelectionAttempts >= SELECTION_RESTORE_MAX_ATTEMPTS) {
      return
    }
    if (this.restoreSelectionTimer !== -1) {
      clearTimeout(this.restoreSelectionTimer)
    }
    this.restoreSelectionTimer = setTimeout((): void => {
      this.restoreSelectionTimer = -1
      this.applyWholeTextSelection(msg, messageClientId)
    }, SELECTION_RESTORE_DEBOUNCE_MS)
  }

  private applyWholeTextSelection(msg: NIMMessageInfo | undefined, messageClientId: string): void {
    if (!this.selectionOpenedByLongPress || !this.showOperationView || this.operationMsg !== msg) {
      return
    }
    this.restoreSelectionAttempts += 1
    // 清空受控选区会先触发一次空选区回调，这段时间内屏蔽“点菜单外”的关闭判定
    this.suppressCollapseClose = true
    this.aiSearchSelectingMessageId = ''
    setTimeout((): void => {
      if (this.selectionOpenedByLongPress && this.showOperationView && this.operationMsg === msg) {
        this.aiSearchSelectingMessageId = messageClientId
      }
      setTimeout((): void => {
        this.suppressCollapseClose = false
      }, SELECTION_RESTORE_DELAY_MS)
    }, SELECTION_RESTORE_DELAY_MS)
  }

  private updateTextSelection(msg: NIMMessageInfo | undefined, text: string, start: number, end: number,
    isTranslation: boolean): void {
    if (this.selectionInputIsMouse) {
      if (!this.suppressCollapseClose && shouldCloseMouseSelectionOnCollapse(start === end,
        this.showOperationView, this.operationMenuPointerHovered, Date.now() - this.operationMenuOpenedAt)) {
        // 鼠标点击菜单外导致文本失焦：结束本次选区，下次右键重新以整条消息打开
        this.showOperationView = false
        this.closeAISearchSelection()
        return
      }
      if (this.selectionOpenedByLongPress && start !== end && !this.isWholeTextRange(start, end)) {
        this.scheduleWholeTextRestore(msg)
      }
      // 鼠标选区范围由整条消息打开或框选回调决定，忽略文本组件的局部选区回调
      return
    }
    Logger.info('ChatKitUI', `[AISearchMarkdownSelect] Team updateTextSelection enter msgId=${msg?.getMessageClientId()} active=${this.aiSearchSelectionState.active} operationSame=${this.operationMsg === msg} mode=${this.translationOperationMode} isTranslation=${isTranslation} start=${start} end=${end} textLength=${text.length}`)
    if (!this.aiSearchSelectionState.active || this.operationMsg !== msg ||
      this.translationOperationMode !== isTranslation) {
      return
    }
    this.aiSearchSelectionState.text = text
    this.aiSearchSelectionState.updateRange(start, end)
    this.translatedActionMsg = isTranslation ? msg : undefined
    this.selectedOperationText = this.aiSearchSelectionState.isAllSelected() ? '' :
    this.aiSearchSelectionState.selectedText()
    this.updateSelectionOperationMenu()
    Logger.info('ChatKitUI', `[AISearchMarkdownSelect] Team updateTextSelection updated allSelected=${this.aiSearchSelectionState.isAllSelected()} selectedLength=${this.selectedOperationText.length}`)
  }

  private openMouseTextSelection(msg: NIMMessageInfo | undefined, text: string, start: number, end: number,
    isTranslation: boolean, area: Area, displayStart: number, displayEnd: number): void {
    if (!msg || this.showMultiSelect || start === end || text.length === 0) {
      return
    }
    this.selectionInputIsMouse = true
    this.selectionOpenedByLongPress = false
    this.cancelWholeTextRestore()
    this.aiSearchSelectionState.openRange(text, start, end, displayStart, displayEnd,
      Number(area.globalPosition.x), Number(area.globalPosition.y) - this.navBarHeight,
      Number(area.width), Number(area.height))
    this.operationMsg = msg
    this.translatedActionMsg = isTranslation ? msg : undefined
    this.translationOperationMode = isTranslation
    this.aiSearchSelectingMessageId = msg.getMessageClientId()
    this.updateSelectionOperationMenu()
    this.operationMenuOpenedAt = Date.now()
  }

  @Builder
  AITranslatePanel() {
    AITranslateView({
      inputText: this.translateInputText,
      translateAccountId: AIUserManager.getAITranslateUser()?.accountId ?? '',
      loginAccountId: ChatKitClient.getLoginUserId(),
      languages: AIUserManager.getAITranslateLanguages(),
      resetKey: this.translateResetKey,
      initialTranslateResult: this.translateResult,
      initialIsLoading: this.translateIsLoading,
      initialIsResultMode: this.translateIsResultMode,
      onTranslateClick: () => {
        return this.getTranslateInputText()
      },
      onResultClick: (text: string) => {
        this.setTranslateInputText(text)
        this.computeScrollHeight()
      },
      onStateChange: (translateResult: string, isResultMode: boolean, isLoading: boolean) => {
        this.translateResult = translateResult
        this.translateIsResultMode = isResultMode
        this.translateIsLoading = isLoading
      },
      onCloseClick: () => {
        this.hideAITranslateView()
      },
      onHeightChange: (height: number) => {
        if (height !== this.translatePanelHeight) {
          this.translatePanelHeight = height
          this.computeScrollHeight()
        }
      }
    })
      .width('100%')
      .height(this.translatePanelHeight)
      .backgroundColor('#F5F5F5')
  }

  /**
   * 是否是@的span
   * @param span
   * @returns
   */
  isAitEditorSpan(span: RichEditorImageSpanResult | RichEditorTextSpanResult): boolean {
    return !(span as RichEditorTextSpanResult).value &&
      !(span as RichEditorImageSpanResult).valueResourceStr?.toString().replaceAll(' ', '');
  }

  /**
   * 获取输入数据
   * @returns
   */
  getMessageText(): string {
    this.aitManager.cleanAit()
    const nodes = collectRichInputTransferNodes(this.controller?.getSpans(), this.builderSpans)
    let text = ''
    nodes.forEach((node) => {
      if (node.type === RichInputTransferNodeType.Ait) {
        this.aitManager.addAitWithText(node.accountId ?? '', node.text, text.length)
      }
      text += node.text
    })
    return text
  }

  private restoreSingleLineTransferNodes(title: string, bodyText: string, bodyNodes: RichInputTransferNode[]) {
    this.controller.deleteSpans()
    this.builderSpans.splice(0, this.builderSpans.length)
    if (title.length > 0) {
      this.controller.addTextSpan(bodyText.length > 0 || bodyNodes.length > 0 ? `${title}\n` : title)
    }
    if (bodyNodes.length > 0) {
      bodyNodes.forEach((node) => {
        if (node.type === RichInputTransferNodeType.Text) {
          if (node.text.length > 0) {
            this.controller.addTextSpan(node.text)
          }
          return
        }

        if (node.type === RichInputTransferNodeType.Emoji) {
          if (node.emojiFile) {
            this.controller.addImageSpan($rawfile(`emoji/${node.emojiFile}`), {
              imageStyle: { size: [16, 16] }
            })
          }
          return
        }

        const spanOffset = this.controller.getCaretOffset()
        this.controller.addBuilderSpan(() => this.AtSpan(node.text), {
          offset: spanOffset
        })
        this.builderSpans.push({
          spanIndex: spanOffset,
          accountId: node.accountId ?? '',
          value: node.text
        })
      })
      return
    }

    if (bodyText.length > 0) {
      this.controller.addTextSpan(bodyText)
    }
  }

  getInputContentLength(): number {
    let length = 0
    this.controller.getSpans().forEach((item) => {
      if (typeof (item as RichEditorImageSpanResult)['imageStyle'] != 'undefined') {
        let span = item as RichEditorImageSpanResult;
        if (span.spanPosition.spanRange) {
          let end = span.spanPosition.spanRange[1];
          if (end > length) {
            length = end;
          }
        }
      } else {
        let span = item as RichEditorTextSpanResult
        if (span.spanPosition.spanRange) {
          let end = span.spanPosition.spanRange[1];
          if (end > length) {
            length = end;
          }
        }
      }
    })
    return length
  }

  async requestChatData() {
    this.chatTeamInfo.setConversationId(this.conversationId)
    this.listScrollPositionReady = false
    this.chatViewModel.onLastReadTimeReady = () => {
      // 首屏可见区就绪后补一次未读位置判断，避免异步状态更新错过首屏滚动。
      if (this.listScrollPositionReady) {
        this.updateLastReadPositionByVisibleArea()
      }
    }
    this.chatViewModel.init(this.conversationId as string, this.chatTeamInfo);
    this.chatViewModel.onOperateMessageInvalid = (messageClientId: string) => {
      this.clearOperationMenuIfMatch(messageClientId)
    }
    this.chatViewModel.loadData()
    this.chatViewModel.setTeamExitListener(() => {
      TeamExitWarningDialog.show(this.getUIContext(), new TeamExitDialogParam(
        () => {
          // 关闭 @列表弹窗（如果打开的话）
          this.getUIContext().getHostContext()?.eventHub.emit('aitDialogClose')
          this.pathStack.clear(false)
          this.getUIContext().getHostContext()?.eventHub.emit('teamExitResetDetail')
          TeamExitWarningDialog.close(this.getUIContext())
        }
      ))
    })
  }

  async showImageDetail(msg?: NIMMessageInfo, onlyMsg?: boolean) {
    try {
      const imageModel =
        onlyMsg ? await getMessageImageUrl(msg, this.chatTeamInfo) : await getMessageImageUrls(msg, this.chatTeamInfo)
      this.imagesIndexModel = imageModel
      this.chatViewModel.isPageVisible = false
      this.imageViewerDialog.open()
    } catch (err) {
      Logger.error('ChatKitUI', err)
    }
  }

  showVideoDetail(msg: NIMMessageInfo) {
    AudioPlayerManager.instance.stopPlayAll()
    this.videoFileUrl = getMessageVideoUrl(msg, this.chatTeamInfo)
    if (this.videoFileUrl == undefined) {
      NECommonUtils.showToast($r('app.string.chat_msg_download_tips'))
      return
    }
    this.videoRatio = getMessageVideoRatio(msg)
    if (this.videoFileUrl) {
      this.chatViewModel.isPageVisible = false
      this.videoViewerDialog.open()
    }
  }

  @Builder
  AtSpan(nickname: string) {
    Text(nickname)
      .fontColor('#FF337EFF');
  }

  /**
   * 通过ID来添加@成员
   * @param senderId
   */
  async addAitUserById(senderId: string) {
    if (!this.controller) {
      return
    }

    // 与 @ 弹窗保持同一候选范围：可 AI 聊数字人 + 群成员
    const candidate = await resolveAitCandidateByAccountId(senderId, this.getAIChatUsers())
    if (!candidate) {
      Logger.warn('ChatKitUI', `ChatTeamPage addAitUserById miss ait candidate senderId=${senderId}`)
      return
    }

    const controller = this.controller
    let aitValue = '@' + candidate.displayName + ' '
    const offset = controller.getCaretOffset()
    controller.addBuilderSpan(() => this.AtSpan(aitValue), {
      offset: offset
    })
    let aitSpan: AitEditorSpan = {
      spanIndex: offset,
      accountId: candidate.accountId,
      value: aitValue,
    }
    this.builderSpans.push(...[aitSpan])
  }

  private async handleAvatarLongPressAit(senderId: string) {
    const target = resolveAvatarLongPressAitTarget(
      this.inputStyle,
      !!this.controller,
      !!this.multiLineInputViewInstance
    )
    if (target === AitInsertTarget.MultiLine) {
      await this.multiLineInputViewInstance?.addAitUserById(senderId)
      this.scheduleMultiLineFocus()
      return
    }
    if (target === AitInsertTarget.SingleLine) {
      await this.addAitUserById(senderId)
      this.scheduleSingleLineFocus()
    }
  }

  /**
   * 从多行正文 RichEditor 提取纯文本
   * 已移至 MultiLineInputView 组件内部处理
   */

  showLocationDetail(msg: NIMMessageInfo) {
    let attachment = msg.message.attachment as V2NIMMessageLocationAttachment

    let queryLocationOptions: sceneMap.LocationQueryOptions = {
      location: {
        latitude: attachment.latitude,
        longitude: attachment.longitude
      },
      name: attachment.address,
      address: attachment.address,
    };
    // 拉起地点详情页
    sceneMap.queryLocation(getContext(this) as common.UIAbilityContext, queryLocationOptions).then(() => {
      Logger.info('ChatKitUI', "netease QueryLocation", "Succeeded in querying location.");
    }).catch((err: BusinessError) => {
      Logger.error('ChatKitUI', "netease QueryLocation", `Failed to query Location, code: ${err.code}, message: ${err.message}`);
    });
  }

  @Builder
  build() {
    NavDestination() {
      Stack() {
        Column() {
          NavigationBackBuilder({
            title: this.chatTeamInfo.conversationName,
            // 听筒模式时显示听筒图标
            titleSuffixIcon: IMKitConfigCenter.enableEarphoneMode
              ? $r('app.media.ic_chat_audio_earphone')
              : undefined,
            leftButtonAction: () => {
              this.pathStack.pop()
            },
            rightButtonIcon: this.showMultiSelect ? undefined : $r('app.media.ic_public_more_dot'),
            rightButtonTitle: this.showMultiSelect ? $r('app.string.chat_msg_dialog_cancel') : undefined,

            rightButtonAction: () => {
              this.goToTeamSettingPage(this.pathStack)
            }
          })

          RelativeContainer() {
        // 防诈条和断网条 - 放在顶部
        Column() {
          // 防诈条
          FraudTipView({
            pathStack: this.pathStack,
            canReport: true,
            canCancel: true
          })

          // 断网条 - 仅在断网时显示
          if (this.chatViewModel.networkBroken) {
            NetworkBrokenBuilder()
          }

          if (shouldShowTopMessageBar(IMKitConfigCenter.enableTopMessage, this.chatViewModel.topMessage)) {
            TopMessageBar({
              topMessage: this.chatViewModel.topMessage,
              chatInfo: this.chatTeamInfo,
              hasTopPermission: this.chatViewModel.hasTopPermission,
              onBarClick: () => {
                this.chatViewModel.jumpToMessage(this.chatViewModel.topMessage)
              },
              onBarClose: () => {
                // 移除置顶
                this.chatViewModel.removeStickyMessage()
              }
            })
          }
        }
        .width('100%')
        .id("tipBannerArea")
        .alignRules({
          top: { anchor: "__container__", align: VerticalAlign.Top },
          left: { anchor: "__container__", align: HorizontalAlign.Start },
          right: { anchor: "__container__", align: HorizontalAlign.End }
        })
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          this.tipBannerHeight = Number(newValue.height) || 0
        })

          List({ scroller: this.listScroller }) {
            LazyForEach(this.chatTeamInfo.msgList, (msg: NIMMessageInfo) => {
              ListItem() {
                MessageComponent({
                  message: msg,
                  chatInfo: this.chatTeamInfo,
                  showSelect: this.showMultiSelect,
                  aiSearchSelectingMessageId: this.aiSearchSelectingMessageId,
                  aiSearchSelectingTranslation: this.translationOperationMode,
                  aiSearchSelectionStart: this.aiSearchSelectionState.displayStart,
                  aiSearchSelectionEnd: this.aiSearchSelectionState.displayEnd,
                  enableReaction: this.chatViewModel.isMessageReactionEnabled(),
                  onReactionClick: async (message: NIMMessageInfo, index: number): Promise<boolean> => {
                    return await this.chatViewModel.toggleQuickComment(message, index)
                  },
                  onOpenReactionPicker: (message: NIMMessageInfo, anchor: NERectData): void => {
                    this.openReactionPickerForMessage(message, anchor)
                  },
                  onMessageClick: {
                    onAvatarClick: (msg: NIMMessageInfo | undefined) => {
                      if (this.showMultiSelect) {
                        return
                      }
                      if (msg != null) {
                        const senderId = msg.getDisplaySenderId()
                        if (senderId == ChatKitClient.getLoginUserId()) {
                          this.pathStack.pushPath({
                            name: RouteNames.MINE_INFO_PAGE
                          })
                        } else {
                          if (senderId && NEAIUserCache.getAIUser(senderId)) {
                            this.pathStack.pushPath({ name: RouteNames.AI_PERSON_INFO_PAGE, param: senderId })
                          } else {
                            this.pathStack.pushPath({ name: RouteNames.PERSON_INFO_PAGE, param: senderId })
                          }
                        }
                      }
                    },
                    onAvatarLongPress: (msg: NIMMessageInfo | undefined) => {
                      if (this.showMultiSelect) {
                        return
                      }
                      if (msg != null) {
                        const accountId = resolveAvatarLongPressAitAccountId(msg.getDisplaySenderId(),
                          ChatKitClient.getLoginUserId())
                        if (accountId) {
                          this.handleAvatarLongPressAit(accountId)
                        }
                      }
                    },
                    onItemLongClick: (event: GestureEvent, msg: NIMMessageInfo | undefined) => {
                      this.handleMessageContextAction(event, msg, ContextActionTrigger.TOUCH_LONG_PRESS)
                    },
                    onItemContextMenu: (event: MouseEvent, msg: NIMMessageInfo | undefined) => {
                      this.handleMessageContextAction(event, msg, ContextActionTrigger.MOUSE_RIGHT_CLICK)
                    },
                    onItemClick: (event: ClickEvent, msg: NIMMessageInfo | undefined) => {
                      if (this.showMultiSelect) {
                        if (msg?.canOperateInMultiSelect()) {
                          if (!msg?.isSelectedMsg) {
                            this.chatViewModel.addSelectMessage(msg)
                          } else {
                            this.chatViewModel.removeSelectMessage(msg)
                          }
                        }
                        return
                      }
                      this.showMessageDetail(msg)
                    },
                    onRevokeEditClick: (_event: ClickEvent, msg: NIMMessageInfo | undefined) => {
                      if (msg?.checkRevokeEdit()) {
                        const controller = this.controller
                        const attachment = msg.revokeInfo?.revokeMsgAttachment
                        const multiLine = attachment && attachment.length > 0 ? parseMultiLineAttachment(attachment) : null

                        this.resetMultiLineDraft()
                        if (!multiLine) {
                          this.exitMultiLineEditMode()
                        }

                        this.clearInput(true)
                        if (msg.isReplyMsg && msg.replyMsg) {
                          this.loadReplyInfo(msg.replyMsg, false)
                        }

                        if (multiLine) {
                          const bodyNodes: RichInputTransferNode[] = []
                          parseMessageText(multiLine.data.body)?.forEach((item: NEEmojiParseResult) => {
                            if (item.text) {
                              getAitNodes(item.startIndex, item.text, msg.message.serverExtension)
                                .forEach((node: ChatAitNode) => {
                                  if (node.segment) {
                                    bodyNodes.push({
                                      type: RichInputTransferNodeType.Ait,
                                      text: node.text,
                                      accountId: node.account ?? ''
                                    })
                                  } else if (node.text.length > 0) {
                                    bodyNodes.push({
                                      type: RichInputTransferNodeType.Text,
                                      text: node.text
                                    })
                                  }
                                })
                            } else if (item.emoji) {
                              bodyNodes.push({
                                type: RichInputTransferNodeType.Emoji,
                                text: item.emoji.tag ?? '',
                                emojiFile: item.emoji.file
                              })
                            }
                          })

                          this.revokeMultiLineContent = JSON.stringify({
                            title: multiLine.data.title,
                            body: multiLine.data.body,
                            bodyNodes: bodyNodes,
                            _ts: Date.now()
                          })
                          return
                        }

                        this.builderSpans.splice(0, this.builderSpans.length)
                        parseMessageText(msg.revokeInfo?.revokeMsgText)?.forEach((item: NEEmojiParseResult) => {
                          let spanIndex = 0
                          if (item.text) {
                            getAitNodes(item.startIndex, item.text, msg.message.serverExtension)
                              .forEach((node: ChatAitNode) => {
                                if (node.segment) {
                                  controller.addBuilderSpan(() => this.AtSpan(node.text));
                                  let aitSpan: AitEditorSpan = {
                                    spanIndex: spanIndex,
                                    accountId: node.account ?? '',
                                    value: node.text,
                                  }
                                  this.builderSpans.push(...[aitSpan])
                                  spanIndex++
                                } else {
                                  controller.addTextSpan(node.text)
                                  spanIndex = spanIndex + node.text.length
                                }
                              })
                          } else if (item.emoji) {
                            controller.addImageSpan($rawfile(`emoji/${item.emoji.file}`),
                              {
                                imageStyle: { size: [16, 16] }
                              })
                            spanIndex++
                          }
                        })

                      } else if (msg?.revokeInfo !== undefined) {
                        NECommonUtils.showToast($r('app.string.chat_revoke_edit_error_tips'))
                      }
                    },
                    onReadReceiptClick: (_event: ClickEvent, msg: NIMMessageInfo | undefined) => {
                      if (ErrorUtils.checkNetworkAndToast()) {
                        this.pathStack.pushPath({ name: RouteNames.CHAT_READ_RECEIPT_PAGE, param: msg?.message })
                      }
                    },
                    onMultiSelect: (select: boolean, msg: NIMMessageInfo | undefined) => {
                      if (msg) {
                        if (select) {
                          this.chatViewModel.addSelectMessage(msg)
                        } else {
                          this.chatViewModel.removeSelectMessage(msg)
                        }
                        this.operationMsg = undefined
                      }
                    },
                    onReplyClick: (event: ClickEvent, msg: NIMMessageInfo | undefined) => {
                      if (msg) {
                        if (this.chatTeamInfo.msgMap.has(msg.getMessageClientId())) {
                          let index = this.chatTeamInfo.searchPosition(msg.getMessageClientId())
                          this.listScroller.scrollToIndex(index)
                        } else {
                          this.showMessageDetail(msg, true)
                        }
                      }
                    },
                    onSendFailClick: (_event: ClickEvent, msg: NIMMessageInfo | undefined) => {
                      if (this.showMultiSelect) {
                        return
                      }
                      if (msg) {
                        this.chatViewModel.resendMessage(msg)
                      }
                    },
                    onTranslatedAreaLongClick: (event: GestureEvent, msg: NIMMessageInfo | undefined) => {
                      this.handleTranslationContextAction(event, msg, ContextActionTrigger.TOUCH_LONG_PRESS)
                    },
                    onTranslatedAreaContextMenu: (event: MouseEvent, msg: NIMMessageInfo | undefined) => {
                      this.handleTranslationContextAction(event, msg, ContextActionTrigger.MOUSE_RIGHT_CLICK)
                    },
                    onTextSelectionChange: (msg: NIMMessageInfo | undefined, text: string, start: number,
                      end: number, isTranslation: boolean) => {
                      this.updateTextSelection(msg, text, start, end, isTranslation)
                    },
                    onMouseTextSelection: (msg: NIMMessageInfo | undefined, text: string, start: number,
                      end: number, isTranslation: boolean, area: Area, displayStart: number,
                      displayEnd: number) => {
                      this.openMouseTextSelection(msg, text, start, end, isTranslation, area, displayStart,
                        displayEnd)
                    },
                    // AI 流式消息 - 停止输出
                    onAIStreamStop: (_event: ClickEvent, msg: NIMMessageInfo | undefined) => {
                      if (msg) {
                        this.chatViewModel.stopAIStream(msg)
                      }
                    },
                    // AI 流式消息 - 重新生成
                    onAIStreamRefresh: (_event: ClickEvent, msg: NIMMessageInfo | undefined) => {
                      if (msg) {
                        this.chatViewModel.regenAIMessage(msg)
                      }
                    },
                  }
                })
              }
            }, (item: NIMMessageInfo, index: number) => {
              try {
                return item.message.messageClientId
              } catch (e) {
                return index.toString()
              }
            })
          }
          .id("chatPageListView")
          .cachedCount(4)
          .padding({ bottom: 5 })
          .maintainVisibleContentPosition(true)
          .onScrollIndex((start: number, end: number) => {
            if (!this.toScroll) {
              if (start >= 0 && start < 3
                && this.listScrollStartPosition > start && this.chatViewModel.canLoadMore()) {
                this.chatViewModel.getMoreMessageList()
              } else if (this.listScrollEndPosition < end && this.chatViewModel.canLoadNext(end)) {
                this.chatViewModel.getNewMessageList()
              }
            }
            this.listScrollEndPosition = end;
            this.listScrollStartPosition = start;
            this.updateLastReadPositionByVisibleArea()
            // 只按当前可见区发送已读回执，避免把未进入视窗的消息提前标记。
            if (this.chatViewModel.isPageVisible) {
              const allMessages = this.chatTeamInfo.msgList.getMessageList()
              const visibleMessages = allMessages.slice(this.listScrollStartPosition, this.listScrollEndPosition + 1)
              this.chatViewModel.getAndSendMessageReceipts(visibleMessages)
            }
            // 检查是否在底部，更新状态
            this.checkIfAtBottom()
          })
          .onScrollStop(() => {
            Logger.debug('ChatKitUI', 'netease to scroll stop:', this.toScroll)
            if (this.toScroll) {
              this.toScroll = false
            }
            // 滚动结束后，重置"正在滚动到底部"标记
            this.isScrollingToBottom = false
          })
          .alignRules({
            left: { anchor: "__container__", align: HorizontalAlign.Start },
            right: { anchor: "__container__", align: HorizontalAlign.End },
            top: { anchor: "tipBannerArea", align: VerticalAlign.Bottom },
          })
          .height(this.scrollHeight - this.bottomMargin - this.tipBannerHeight)
          .onScrollStart(() => {
            if (!this.consumePanelCollapseScroll()) {
              this.showOperationView = false
              this.closeAISearchSelection()
            }
          })
          .onTouch((event) => {
            if (event.type == TouchType.Down) {
              this.suppressScrollCloseForPanelCollapse = false
              // 与 10.9.60 一致：触屏点菜单外即关闭菜单并收起选区；
              // 只保留菜单刚弹出 200ms 内的保护，避免系统调整选区时的抖动把菜单自己关掉。
              if (this.showOperationView && Date.now() - this.operationMenuOpenedAt < TOUCH_MENU_SETTLE_MS) {
                return
              }
              this.showOperationView = false
              this.closeAISearchSelection()
              // 收起键盘同样会改变列表高度并打断长按，改到长按命中或抬手后再收
              this.markKeyboardCollapsePending()
              // 多行模式下点击消息列表不切换模式，只收起键盘
              if (this.inputStyle === InputStyleType.Multiline) {
                return
              }
              // 非多行模式：收起 emoji/more/record 面板
              this.pendingExpandPanelAfterKeyboardHide = false
              // 不在这里立即收起：布局变化会打断长按，改到抬手或长按命中后再收
              this.markBottomPanelCollapsePending()
            } else if (event.type == TouchType.Up || event.type == TouchType.Cancel) {
              this.flushPressLayoutCollapse(this.showOperationView)
            }
          })

          Column() {
            if (this.showTranslateView && !this.showMultiSelect) {
              this.AITranslatePanel()
            }
          }
            .height(this.getChatInputContainerHeight())
            .backgroundColor(Color.Transparent)
            .backgroundColor($r('app.color.chat_input_background'))
            .id("chat_input")
            .alignRules({
              left: { anchor: "__container__", align: HorizontalAlign.Start },
              right: { anchor: "__container__", align: HorizontalAlign.End },
              top: { anchor: "chatPageListView", align: VerticalAlign.Bottom },
            })

          // 紧贴输入框下方的一条同色条：只负责盖住输入框底边与窗口底边之间的缝，
          // 不改变输入框高度、不影响消息区布局。
          Column()
            .width('100%')
            .height(8)
            .backgroundColor($r('app.color.chat_input_background'))
            .alignRules({
              left: { anchor: "__container__", align: HorizontalAlign.Start },
              right: { anchor: "__container__", align: HorizontalAlign.End },
              top: { anchor: "chat_input", align: VerticalAlign.Bottom },
            })

          // 单行输入框：使用 visibility 控制显隐，避免组件销毁导致内容丢失
          if (this.hideInput === false) {
            NEChatInputView({
              aitManager: this.aitManager,
              controller: this.controller,
              builderSpans: this.builderSpans,
              placeHolder: (this.chatTeamInfo.conversationName ?? '').length > 15 ?
                this.chatTeamInfo.conversationName?.substring(0, 15) + '...' : this.chatTeamInfo.conversationName,
              replyMsg: this.replyMsg,
              chatInfo: this.chatTeamInfo,
              revokeMultiLineContent: this.revokeMultiLineContent,
              onRestoreMultiLineContent: (title: string, body: string, bodyNodes: RichInputTransferNode[]) => {
                const restoredContent = restoreMultiLineContent(title, body, bodyNodes)
                // 恢复撤回重编辑的多行内容
                this.multiLineTitle = restoredContent.title
                this.multiLineBody = restoredContent.body
                this.multiLineBodyNodes = restoredContent.bodyNodes
                // 如果当前已经在多行模式，需要直接更新 MultiLineInputView 的内容
                if (this.inputStyle === InputStyleType.Multiline && this.multiLineInputViewInstance) {
                  this.multiLineInputViewInstance.setContent(restoredContent.title, restoredContent.body,
                    restoredContent.bodyNodes)
                }
              },
              onDidClickCloseReply: () => {
                this.clearInput(false)
              },
              onInputTextChange: (_hasText: boolean) => {
                this.syncTranslateInputText()
              },
              onDidClickImage: () => {
                this.showOperationView = false
                MediaUtils.showImageVideoPicker().then((result) => {
                  if (result.errorMsg == null && result.uri) {
                    if (result.type === photoAccessHelper.PhotoType.IMAGE) {
                      this.chatViewModel.sendImageMessage(result.uri);
                    } else if (result.type === photoAccessHelper.PhotoType.VIDEO) {
                      this.chatViewModel.sendVideoMessage(result.uri, result.duration, result.width, result.height);
                    }
                    // 发送图片/视频后滚动到最新消息
                    this.scrollToNewMessage()
                  }
                })
              },
              onDidClickAudio: () => {
                let context = getContext(this) as common.UIAbilityContext
                this.showOperationView = false
                this.getUIContext().getFocusController().clearFocus()
                PermissionsUtils.reqPermissionsFromUser(['ohos.permission.MICROPHONE'], context).then((result) => {
                  if (this.chatViewModel.isMuteModel) {
                    return
                  }
                  if (result.grantStatus == true) {
                    if (this.inputStyle == InputStyleType.Record) {
                      this.pendingExpandPanelAfterKeyboardHide = false
                      this.expandHeight = 0
                      this.inputStyle = InputStyleType.None;
                      this.computeScrollHeight()
                    } else {
                      this.pendingExpandPanelAfterKeyboardHide = this.keyboardHeight > 10
                      this.inputStyle = InputStyleType.Record
                      this.expandHeight = ChatConst.messageInputAreaHeight
                      this.computeScrollHeight()
                    }

                  } else {
                    NECommonUtils.showToast($r('app.string.chat_permission_deny_tips'))
                  }
                })

              },
              onDidClickEmoji: () => {
                this.showOperationView = false
                if (this.inputStyle == InputStyleType.Emoji) {
                  this.pendingExpandPanelAfterKeyboardHide = false
                  this.expandHeight = 0
                  this.inputStyle = InputStyleType.None;
                  this.computeScrollHeight()
                } else {
                  this.pendingExpandPanelAfterKeyboardHide = this.keyboardHeight > 10
                  this.inputStyle = InputStyleType.Emoji
                  this.expandHeight = ChatConst.messageInputAreaHeight
                  this.computeScrollHeight()
                }
              },
              onDidClickMore: () => {
                this.showOperationView = false
                if (this.inputStyle == InputStyleType.More) {
                  this.pendingExpandPanelAfterKeyboardHide = false
                  this.expandHeight = 0
                  this.inputStyle = InputStyleType.None;
                  this.computeScrollHeight()
                } else {
                  this.pendingExpandPanelAfterKeyboardHide = this.keyboardHeight > 10
                  this.inputStyle = InputStyleType.More
                  this.expandHeight = ChatConst.messageInputAreaHeight
                  this.computeScrollHeight()
                }
              },
              onSendTextMessage: () => {
                const text = this.getMessageText()
                let textSend = text.trimEnd()
                this.showOperationView = false
                const draft = resolveCollapsedMultiLineDraft(this.getMessageText(), this.collapsedMultiLineTitle)
                if (draft.isDraft) {
                  // 收起后的换行消息草稿按换行消息发送；手工输入的换行文本仍走普通文本
                  // @ 文案自带结尾空格，带 @ 时不能再 trim，否则 serverExtension 与正文错位
                  const draftBody = this.aitManager.getAitModel() === undefined ? draft.body.trimEnd() : draft.body
                  if (draftBody.length <= 0) {
                    NECommonUtils.showToast($r('app.string.null_message_not_support'))
                    return
                  }
                  // 收起后的草稿 @ 坐标含「标题+换行」前缀，发送前平移到正文内
                  rebaseCollapsedAitToBody(this.aitManager, draft.title)
                  this.chatViewModel.sendMultiLineMessage(draft.title, draftBody, this.replyMsg,
                    this.aitManager.aitModel, this.getAitPushList(), this.getFirstAitAIUserAccount())
                    .then((sent: boolean) => {
                      if (!sent) {
                        NECommonUtils.showToast($r('app.string.chat_message_send_blocked'))
                        return
                      }
                      this.clearInput(true)
                    })
                  return
                }
                if (textSend.length <= 0) {
                  NECommonUtils.showToast($r('app.string.null_message_not_support'))
                  return
                }
                if (text.length - textSend.length <= 1) {
                  textSend = text
                }
                this.chatViewModel.sendTextMessage(textSend, this.replyMsg, this.aitManager.aitModel,
                  this.getAitPushList(), this.getFirstAitAIUserAccount()).then((sent: boolean) => {
                  if (!sent) {
                    NECommonUtils.showToast($r('app.string.chat_message_send_blocked'))
                    return
                  }
                  this.clearInput(true)
                })
                this.aitManager.cleanAit()
                this.builderSpans.splice(0, this.builderSpans.length)
                this.resetAITranslateView()
                this.scrollToNewMessage()
              },
              onSendMultiLineMessage: (title: string, body: string) => {
                this.showOperationView = false
                // ChatInputView 的多行模式（撤回重编辑），也传递 @ 信息
                this.chatViewModel.sendMultiLineMessage(title, body, this.replyMsg, this.aitManager.aitModel,
                  this.getAitPushList(), this.getFirstAitAIUserAccount()).then((sent: boolean) => {
                  if (!sent) {
                    NECommonUtils.showToast($r('app.string.chat_message_send_blocked'))
                    return
                  }
                  this.clearInput(true)
                })
                this.resetAITranslateView()
                // 发送后滚动到最新消息
                this.scrollToNewMessage()
              },
              onMultilineModeChange: (
                isMultiline: boolean,
                transferTitle?: string,
                transferBody?: string,
                transferBodyNodes?: RichInputTransferNode[]
              ) => {
                this.showOperationView = false
                if (isMultiline) {
                  this.collapsedMultiLineTitle = ''
                  this.inputStyle = InputStyleType.Multiline
                  // 多行模式：隐藏单行输入框，使用 expandHeight 显示多行面板
                  this.bottomHeight = 0
                  // 有回复时高度增加 36（32px 回复预览 + 4px margin）
                  this.expandHeight = this.replyMsg ? 186 : 150
                  this.computeScrollHeight()
                  // 单行 → 多行转换：
                  // - 单行第一行 → 多行标题
                  // - 单行第二行起 → 多行正文
                  this.multiLineTitle = transferTitle ?? ''
                  this.multiLineBody = transferBody ?? ''
                  this.multiLineBodyNodes = transferBodyNodes ?? []
                  this.scrollToNewMessage()
                } else {
                  this.collapsedMultiLineTitle = transferTitle ?? ''
                  this.inputStyle = InputStyleType.None
                  this.bottomHeight = this.getSingleLineInputHeight()
                  this.expandHeight = 0
                  this.computeScrollHeight()
                  this.restoreSingleLineTransferNodes(transferTitle ?? '', transferBody ?? '', transferBodyNodes ?? [])
                  this.multiLineBodyNodes = []
                }
              },
              conversationName: this.chatTeamInfo.team?.name ?? '',
              inputStyle: this.inputStyle,
              mute: this.chatViewModel.isMuteModel,
              enableAIHelper: false,
              teamId: this.chatTeamInfo.team?.teamId,
              team: this.chatTeamInfo.team,
              showAitAll: true,
              showAIUserAit: this.canAitAIUser(),
              showTeamMemberAit: true,
              aiUsers: this.getAIChatUsers()
            }).alignRules({
              left: { anchor: "chat_input", align: HorizontalAlign.Start },
              right: { anchor: "chat_input", align: HorizontalAlign.End },
              bottom: { anchor: "chat_input", align: VerticalAlign.Bottom },
            }).height(this.bottomHeight)
              .backgroundColor(this.chatViewModel.isMuteModel ? '#ffE9EFF5' : $r('app.color.chat_input_background'))
              .visibility(this.showMultiSelect ? Visibility.None : Visibility.Visible)
          }

          // 多选操作栏
          if (this.showMultiSelect) {
            ChatMultiSelectView({
              isEnable: this.multiSelectCount > 0,
              onMultiForward: () => {
                if (ChatKitClient.connectBroken()) {
                  NECommonUtils.showToast($r('app.string.chat_network_error_tips'))
                } else {
                  this.multiForwardMessage()
                }
              },
              onSingleForward: () => {
                if (ChatKitClient.connectBroken()) {
                  NECommonUtils.showToast($r('app.string.chat_network_error_tips'))
                } else {
                  this.singleForwardMessage()
                }
              },
              onMultiDelete: () => {
                let selectMsg = this.chatViewModel.getSelectMessageList()
                if (selectMsg.length > ChatConst.messageDeleteLimit) {
                  NECommonUtils.showToast($r('app.string.chat_multi_delete_limit_tips', ChatConst.messageDeleteLimit))
                } else {
                  this.showDialogToDelete(selectMsg)
                }
              },
            }).width('100%').height(this.bottomHeight)
              .alignRules({
                left: { anchor: "chat_input", align: HorizontalAlign.Start },
                right: { anchor: "chat_input", align: HorizontalAlign.End },
                bottom: { anchor: "chat_input", align: VerticalAlign.Bottom },
              }).backgroundColor($r('app.color.chat_input_background'))
          }

          Column() {
            if (this.inputStyle === InputStyleType.Record) {
              NEAudioRecordView({
                shouldStop: this.shouldStopRecord,
                onRecordAudio: (filepath, duration) => {
                  if (this.chatViewModel.isMuteModel) {
                    return
                  }
                  Logger.info('ChatKitUI', "net ease record audio " + filepath);
                  this.chatViewModel.sendAudioMessage(filepath, duration)

                },
                onRecordStart: () => {
                  if (this.chatViewModel.isMuteModel) {
                    AudioRecordManager.instance.setCancelled(true)
                    this.shouldStopRecord = true
                    return
                  }
                  this.hideInput = true
                },
                onRecordEnd: () => {
                  this.hideInput = false
                }
              })
                .width('100%')
                .height(150)
                .alignRules({
                  left: { anchor: "__container__", align: HorizontalAlign.Start },
                  right: { anchor: "__container__", align: HorizontalAlign.End },
                  top: { anchor: "__container__", align: VerticalAlign.Top },
                })
            } else if (this.inputStyle === InputStyleType.More) {
              NEChatMoreOperation({
                dataList: this.operationMoreDataList, onDidClick: (data) => {
                  let context = getContext(this) as common.UIAbilityContext;
                  if (data.type == NEChatMoreOperationType.Video) {
                    PermissionsUtils.reqPermissionsFromUser(['ohos.permission.CAMERA'], context).then((result) => {
                      if (result.grantStatus == true) {
                        this.selectVideoView.open()
                      } else {
                        NECommonUtils.showToast($r('app.string.chat_permission_deny_tips'))
                      }
                    })
                  } else if (data.type == NEChatMoreOperationType.File) {
                    Logger.info('ChatKitUI', "net ease click file")
                    MediaUtils.showFilePicker().then((result) => {
                      if (result.errorMsg == null && result.uri) {
                        this.chatViewModel.sendFileMessage(result.uri);
                      }
                    })
                  } else if (data.type == NEChatMoreOperationType.Location) {
                    PermissionsUtils.reqPermissionsFromUser(['ohos.permission.LOCATION',
                      'ohos.permission.APPROXIMATELY_LOCATION'], context).then((result) => {
                      if (result.grantStatus == true) {
                        let locationChoosingOptions: sceneMap.LocationChoosingOptions = {
                          // 展示搜索控件
                          searchEnabled: true,
                          // 展示附近Poi
                          showNearbyPoi: true
                        };
                        // 拉起地点选取页
                        sceneMap.chooseLocation(getContext(this) as common.UIAbilityContext, locationChoosingOptions)
                          .then((data) => {
                            this.chatViewModel.sendLocationMessage(data)
                            Logger.info('ChatKitUI', "ChooseLocation", "Succeeded in choosing location.");
                          })
                          .catch((err: BusinessError) => {
                            Logger.error('ChatKitUI', "ChooseLocation",
                              `Failed to choose location, code: ${err.code}, message: ${err.message}`);
                            // NECommonUtils.showToast(`code: ${err.code}, message: ${err.message}`)
                          });
                      } else {
                        NECommonUtils.showToast($r('app.string.chat_permission_deny_tips'))
                      }
                    })
                  } else if (data.type == NEChatMoreOperationType.Translate) {
                    this.showAITranslateView()
                  }

                }
              }).padding({ top: 10 })
                .width('100%')
                .height(150)
                .alignRules({
                  left: { anchor: "__container__", align: HorizontalAlign.Start },
                  right: { anchor: "__container__", align: HorizontalAlign.End },
                  top: { anchor: "__container__", align: VerticalAlign.Top },
                })
            } else if (this.inputStyle === InputStyleType.Emoji) {
              NEChatEmojiView({
                onStickerClick: (sticker) => {
                  this.chatViewModel.sendImageResourceMessage(sticker.image, sticker.fileName)
                },
                onDidClick: (emoji) => {
                  Logger.info('ChatKitUI', "net ease click emoji", emoji);
                  if (emoji.type === NIMEmoticonType.file) {
                    this.controller.addImageSpan($rawfile(`emoji/${emoji.file}`),
                      {
                        offset: this.controller.getCaretOffset(),
                        imageStyle: { size: [16, 16] }
                      })
                  } else if (emoji.type === NIMEmoticonType.delete) {
                    if (this.controller) {
                      let index = this.controller.getCaretOffset()
                      if (index > 0) {
                        this.controller.deleteSpans({
                          start: index - 1,
                          end: index
                        })
                      }
                    }
                  }
                },
                onEmojiSendMessage: () => {
                  const text = this.getMessageText()
                  let textSend = text.trimEnd()
                  if (textSend.length <= 0) {
                    NECommonUtils.showToast($r('app.string.null_message_not_support'))
                    return
                  }
                  if (text.length - textSend.length <= 1) {
                    textSend = text
                  }
                  this.chatViewModel.sendTextMessage(textSend, this.replyMsg, this.aitManager.aitModel,
                    this.getAitPushList(), this.getFirstAitAIUserAccount()).then((sent: boolean) => {
                    if (!sent) {
                      NECommonUtils.showToast($r('app.string.chat_message_send_blocked'))
                      return
                    }
                    this.clearInput(true)
                  })
                  this.aitManager.cleanAit()
                  this.builderSpans.splice(0, this.builderSpans.length)
                  this.resetAITranslateView()
                  this.scrollToNewMessage()
                }
              }).padding({ top: 0 })
                .width('100%')
                .height(170)
                .alignRules({
                  left: { anchor: "__container__", align: HorizontalAlign.Start },
                  right: { anchor: "__container__", align: HorizontalAlign.End },
                  top: { anchor: "__container__", align: VerticalAlign.Top }
                })
            } else if (this.inputStyle === InputStyleType.Multiline) {
              // 多行输入模式面板：使用 visibility 控制显隐，避免组件销毁导致内容丢失
              Column() {
                MultiLineInputView({
                teamId: this.chatTeamInfo.team?.teamId,
                team: this.chatTeamInfo.team,
                showAitAll: true,
                showAIUserAit: this.canAitAIUser(),
                showTeamMemberAit: true,
                aiUsers: this.getAIChatUsers(),
                conversationName: this.chatTeamInfo.conversationName ?? '',
                initialTitle: this.multiLineTitle,
                initialBody: this.multiLineBody,
                initialBodyNodes: this.multiLineBodyNodes,
                aitManager: this.aitManager,
                replyMsg: this.replyMsg,
                chatInfo: this.chatTeamInfo,
                onInputTextChange: (hasText: boolean) => {
                  this.syncTranslateInputText()
                  // 群聊暂不支持"正在输入"功能，此回调预留
                  // 如果未来需要支持，可以在此调用 ViewModel 方法
                },
                onComponentReady: (instance: MultiLineInputView) => {
                  // 保存组件实例引用
                  this.multiLineInputViewInstance = instance
                },
                onCloseReply: () => {
                  this.replyMsg = undefined
                  // 恢复到无回复时的高度（保持键盘状态）
                  this.expandHeight = 150
                  this.computeScrollHeight()
                },
                onSendMultiLineMessage: (title: string, body: string) => {
                  // 发送消息
                  const replyMsgBeforeSend: NIMMessageInfo | undefined = this.replyMsg
                  const sending: Promise<boolean> = title.length > 0
                    ? this.chatViewModel.sendMultiLineMessage(title, body, this.replyMsg, this.aitManager.aitModel,
                      this.getAitPushList(), this.getFirstAitAIUserAccount())
                    : this.chatViewModel.sendTextMessage(body, this.replyMsg, this.aitManager.aitModel,
                      this.getAitPushList(), this.getFirstAitAIUserAccount())
                  // 引用栏和标题+正文一样，发送后立即清掉：断网时发送要等协议超时（约 15 秒），不能跟着卡住
                  this.setMultiLineReply(undefined)
                  sending.then((sent: boolean) => {
                    if (!sent) {
                      NECommonUtils.showToast($r('app.string.chat_message_send_blocked'))
                      // 多行面板在回调后会自行清空，拦截时把用户内容放回去
                      this.multiLineInputViewInstance?.setContent(title, body)
                      // 拦截时引用栏也放回
                      this.setMultiLineReply(replyMsgBeforeSend)
                      return
                    }
                    this.aitManager.cleanAit()
                    // 清空 Page 层的缓存
                    this.multiLineTitle = ''
                    this.multiLineBody = ''
                    this.multiLineBodyNodes = []
                    this.resetAITranslateView()
                    this.scrollToNewMessage()
                  })
                },
                onCollapseClick: (title: string, bodyText: string, bodyNodes: RichInputTransferNode[]) => {
                  // 收起按钮点击
                  this.collapsedMultiLineTitle = title
                  this.multiLineTitle = ''
                  this.multiLineBody = ''
                  this.multiLineBodyNodes = []
                  // 切换回单行模式
                  this.inputStyle = InputStyleType.None
                  this.bottomHeight = this.getSingleLineInputHeight()
                  this.expandHeight = 0
                  this.computeScrollHeight()
                  this.restoreSingleLineTransferNodes(title, bodyText, bodyNodes)
                }
              })
              }
              .width('100%')
              .visibility(this.showMultiSelect ? Visibility.None : Visibility.Visible)
            }
          }
          .height(this.getInputExpandContainerHeight())
          .width('100%')
          .alignRules({
            left: { anchor: "__container__", align: HorizontalAlign.Start },
            right: { anchor: "__container__", align: HorizontalAlign.End },
            top: { anchor: "chat_input", align: VerticalAlign.Bottom },
          })
          .id("input_expand_back_container")
          .backgroundColor($r('app.color.chat_input_background'))

          // 更多/多行/表情面板展开时，最底节点变成这个面板，同样在它底边补一条同色条，
          // 盖住面板底边与窗口底边之间的缝（2in1/PC 白条）
          Column()
            .width('100%')
            .height(8)
            .backgroundColor($r('app.color.chat_input_background'))
            .alignRules({
              left: { anchor: "input_expand_back_container", align: HorizontalAlign.Start },
              right: { anchor: "input_expand_back_container", align: HorizontalAlign.End },
              top: { anchor: "input_expand_back_container", align: VerticalAlign.Bottom },
            })

          // 滚动到新消息按钮
          if (this.chatViewModel.shouldShowLastReadPosition && !this.showMultiSelect) {
            Row() {
              Image($r('app.media.ic_chat_scroll_down'))
                .width(16)
                .height(16)
                .fillColor('#007AFF')
                .rotate({ angle: 180 })
                .margin({ right: 8 })

              Text(this.chatViewModel.lastReadUnreadOverflow ?
                $r('app.string.chat_last_read_message_count_overflow') :
                $r('app.string.chat_last_read_message_count', this.chatViewModel.lastReadUnreadCount))
                .fontSize(14)
                .fontColor('#007AFF')
            }
            .backgroundColor(Color.White)
            .borderRadius({
              topLeft: 20,
              bottomLeft: 20,
              topRight: 0,
              bottomRight: 0
            })
            .padding(12)
            .alignRules({
              right: { anchor: "__container__", align: HorizontalAlign.End },
              top: { anchor: "tipBannerArea", align: VerticalAlign.Bottom }
            })
            .margin({ top: 18 })
            .enabled(!this.chatViewModel.isLastReadPositionLocating)
            .opacity(this.chatViewModel.isLastReadPositionLocating ? 0.6 : 1)
            .accessibilityText(this.chatViewModel.lastReadUnreadOverflow ?
              $r('app.string.chat_last_read_message_count_overflow') :
              $r('app.string.chat_last_read_message_count', this.chatViewModel.lastReadUnreadCount))
            .onClick(() => {
              this.chatViewModel.jumpToLastReadPosition()
            })
            .shadow({
              radius: 20,
              color: '#20000000',
              offsetX: 0,
              offsetY: 4
            })
          }

          if (this.showScrollToNewMessageButton && !this.showMultiSelect) {
            Row() {
              Image($r('app.media.ic_chat_scroll_down'))
                .width(16)
                .height(16)
                .fillColor('#007AFF')
                .margin({ right: this.newMessageCount > 0 ? 8 : 0 })

              if (this.newMessageCount > 0) {
                Text($r('app.string.chat_new_message_count', this.newMessageCount))
                  .fontSize(14)
                  .fontColor('#007AFF')
              }
            }
            // .height(36)
            .backgroundColor(Color.White)
            .borderRadius(this.newMessageCount > 0 ?
              {
                topLeft: 20,
                bottomLeft: 20,
                topRight: 0,
                bottomRight: 0
              } : 20)
            .padding(12)
            .alignRules({
              right: { anchor: "__container__", align: HorizontalAlign.End },
              bottom: { anchor: "chat_input", align: VerticalAlign.Top }
            })
            .margin({ right: this.newMessageCount > 0 ? 0 : 16, bottom: 18 })
            .onClick(() => {
              this.scrollToNewMessage()
            })
            .shadow({
              radius: 20,
              color: '#20000000',
              offsetX: 0,
              offsetY: 4
            })
          }

          if (this.showOperationView) {
            MessageOperationView({
              operateMsg: this.operationMsg,
              operationItems: this.operationMenuItems,
              topMessage: this.chatViewModel.topMessage,
              enableReaction: this.chatViewModel.isMessageReactionEnabled() &&
                shouldEnableReactionForSelection(this.aiSearchSelectionState.active,
                this.aiSearchSelectionState.isAllSelected(), this.translationOperationMode),
              reactionExpanded: this.reactionMenuExpanded,
              onReactionExpandedChange: (expanded: boolean): void => {
                this.updateReactionMenuPosition(expanded)
              },
              onPointerHoverChange: (hovered: boolean): void => {
                this.operationMenuPointerHovered = hovered
              },
              didClickReaction: (index: number): void => {
                this.showOperationView = false
                this.reactionMenuExpanded = false
                this.closeAISearchSelection()
                if (this.operationMsg !== undefined) {
                  this.chatViewModel.toggleQuickComment(this.operationMsg, index)
                }
              },
              didClickItem: (item: MessageOperationItem) => {
                Logger.info('ChatKitUI', 'net ease click operation item event')
                this.showOperationView = false
                if (this.operationMsg == undefined) {
                  return;
                }

                if (item.operationType == MessageOperationType.Copy) {
                  // 获取要复制的文本内容
                  let copyText = this.getOperationText()
                  const pasteboardData =
                    pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, copyText)
                  pasteboard.getSystemPasteboard().setDataSync(pasteboardData)
                  NECommonUtils.showToast($r('app.string.chat_message_copy_success_tips'))
                } else if (item.operationType == MessageOperationType.Delete) {
                  this.showDialogToDelete([this.operationMsg])
                } else if (item.operationType == MessageOperationType.Undo) {
                  this.showDialogToRevoke(this.operationMsg)
                } else if (item.operationType == MessageOperationType.Forward) {
                  // 转发
                  // Keep forward content consistent during selection
                  const useTranslatedText = this.translationOperationMode
                  const translatedText = useTranslatedText ?
                    MessageTranslationService.instance.getTranslatedDisplayText(this.operationMsg) : ''
                  this.forwardMessageAction = (selectedList: ConversationSelectModel[]) => {
                    if (useTranslatedText) {
                      if (translatedText.length === 0) {
                        return
                      }
                      this.forwardMessages = [ChatRepo.createTextMessage(translatedText)]
                    } else if (this.operationMsg?.message) {
                      this.forwardMessages = [this.operationMsg.message]
                    } else {
                      return
                    }
                    if (this.operationMsg?.message) {
                      this.forwardConversations = selectedList
                      this.currentConversationName = this.chatTeamInfo.team?.name
                      this.isForwardDialogOpen = true
                      this.forwardMessageDialog.open()
                    }
                  }
                  this.forwardType = $r('app.string.chat_operation_forward')
                  this.pathStack.pushPath({
                    name: RouteNames.CONVERSATION_SELECT_PAGE,
                    param: new ConversationSelectParam([], conversationSelectLimitCount, this.forwardMessageAction)
                  })
                } else if (item.operationType == MessageOperationType.Collection) {
                  // 收藏
                  this.chatViewModel.collectionMessage(this.operationMsg)
                } else if (item.operationType == MessageOperationType.Pin) {
                  this.chatViewModel.pinMessage(this.operationMsg)
                } else if (item.operationType == MessageOperationType.Unpin) {
                  this.chatViewModel.unpinMessage(this.operationMsg)
                } else if (item.operationType == MessageOperationType.Select) {
                  this.chatViewModel.clearSelectMessage()
                  this.chatViewModel.addSelectMessage(this.operationMsg)
                  this.showMultiSelect = true
                  this.bottomHeight = 100
                } else if (item.operationType == MessageOperationType.Reply) {
                  this.loadReplyInfo(this.operationMsg, true)
                } else if (item.operationType == MessageOperationType.VoicePlayMode) {
                  // 切换语音播放模式
                  const newMode = !IMKitConfigCenter.enableEarphoneMode
                  IMKitConfigCenter.enableEarphoneMode = newMode
                  AppStorage.setOrCreate(CommonConstants.KEY_SETTING_EARPIECE_MODE, newMode)
                  // 播放中立刻切换输出设备
                  AudioPlayerManager.instance.switchAudioOutputDevice(newMode)
                  // 显示 Toast 提示
                  if (newMode) {
                    NECommonUtils.showToast($r('app.string.chat_message_audio_earphone_tip'))
                  } else {
                    NECommonUtils.showToast($r('app.string.chat_message_audio_speaker_tip'))
                  }
                } else if (item.operationType == MessageOperationType.TopSticky) {
                  // 置顶消息
                  if (havePermissionForTopSticky(
                    this.chatTeamInfo?.team,
                    this.chatTeamInfo?.getCurrentUserTeamMember()?.memberRole
                  )) {
                    this.chatViewModel.addStickyMessage(this.operationMsg)
                  } else {
                    NECommonUtils.showToast($r('app.string.chat_top_no_permission'))
                  }
                } else if (item.operationType == MessageOperationType.UnTopSticky) {
                  // 取消置顶消息
                  if (havePermissionForTopSticky(
                    this.chatTeamInfo?.team,
                    this.chatTeamInfo?.getCurrentUserTeamMember()?.memberRole
                  )) {
                    this.chatViewModel.removeStickyMessage()
                  } else {
                    NECommonUtils.showToast($r('app.string.chat_top_no_permission'))
                  }
                } else if (item.operationType == MessageOperationType.VoiceToText) {
                  // 语音转文字
                  this.chatViewModel.voiceToText(this.operationMsg)
                } else if (item.operationType == MessageOperationType.Translate) {
                  MessageTranslationService.instance.translate(this.operationMsg)
                } else if (item.operationType == MessageOperationType.HideTranslation) {
                  MessageTranslationService.instance.hideTranslation(this.operationMsg)
                } else if (item.operationType == MessageOperationType.AISearch) {
                  const keyword = this.getAISearchOperationText().trim()
                  if (keyword.length > 0) {
                    if (ChatKitClient.connectBroken()) {
                      NECommonUtils.showToast($r('app.string.chat_ai_search_network_error'))
                      this.translationOperationMode = false
                      this.operationMenuItems = undefined
                      this.selectedOperationText = ''
                      this.closeAISearchSelection()
                      return
                    }
                    this.aiSearchKeyword = keyword
                    this.showAISearchPanel = true
                  }
                }
                this.translationOperationMode = false
                this.operationMenuItems = undefined
                this.selectedOperationText = ''
                this.closeAISearchSelection()
              }
            })
              .position({ x: this.operationRect.x, y: this.operationRect.y })
              .zIndex(1000)
              .borderRadius(8)
              .shadow(ShadowStyle.OUTER_DEFAULT_MD)
              // 淡入淡出：与弹窗类面板观感一致
              .transition(TransitionEffect.OPACITY.animation({ duration: 150, curve: Curve.EaseInOut }))
              .keyboardShortcut('c', [ModifierKey.CTRL], () => {
                this.copyOperationText()
              })

          }

          }
      .margin({ bottom: this.bottomMargin })
      .expandSafeArea([SafeAreaType.KEYBOARD])
      .layoutWeight(1)
      .width('100%')
      .height('100%')
        }
        .width('100%')
        .height('100%')
        // 内容列刷白：输入框上方那段空隙保持白色，聊天区外观不变
        .backgroundColor(Color.White)

        if (this.showReactionPickerPanel) {
          // 点面板外任意位置关闭
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#00000000')
            .onClick(() => this.closeReactionPickerPanel())
            .transition(TransitionEffect.OPACITY.animation({ duration: 150, curve: Curve.EaseInOut }))

          Column() {
            MessageReactionPicker({
              expanded: true,
              showExpandButton: false,
              onReactionClick: (index: number): void => {
                this.onReactionPickerSelect(index)
              }
            })
              .width(this.reactionPickerWidthVp)
              .backgroundColor(Color.White)
              .borderRadius(8)
          }
          .width(this.reactionPickerWidthVp)
          .position({ x: this.reactionPickerRect.x, y: this.reactionPickerRect.y })
          .zIndex(1001)
          .borderRadius(8)
          .shadow(ShadowStyle.OUTER_DEFAULT_MD)
          .onTouch((event: TouchEvent) => {
            event.stopPropagation()
          })
          .transition(TransitionEffect.OPACITY.animation({ duration: 150, curve: Curve.EaseInOut }))
        }

        if (this.showAISearchPanel) {
          Column()
            .width('100%')
            .height(220)
            .backgroundColor(Color.White)
            .position({ x: 0, y: '100%' })
            .offset({ y: -1 })
            .zIndex(99)

          AISearchPanel({
            keyword: this.aiSearchKeyword,
            onClose: () => {
              this.showAISearchPanel = false
              this.aiSearchKeyword = ''
            }
          })
            .position({ x: 0, y: 0 })
            .zIndex(100)
        }
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldValue: Area, newValue: Area) => {
        const width = Number(newValue.width) || 0
        if (width > 0 && width !== this.screenWidth) {
          this.screenWidth = width
        }
        this.screenOriginX = Number(newValue.globalPosition.x) || 0
        this.measuredAreaWidth = width
      })
    }
    .hideTitleBar(true)
    // 内容列之外、输入框下方那条缝用输入框底色兜住（纯颜色，无新增节点）
    .backgroundColor($r('app.color.chat_input_background'))
    .onReady((context: NavDestinationContext) => {
      this.pathStack = context.pathStack
      let param = this.pathStack.getParamByName("ChatTeamPage") as string[];
      if (param.length > 0) {
        this.conversationId = param[0];
        this.requestChatData();
      } else {
        this.pathStack.removeByName("ChatTeamPage")
      }
    })
    .onShown(() => {
      // 页面显示时设置为可见
      this.chatViewModel.isPageVisible = true
      if (!this.firstLoadData) {
        // 首屏滚动位置未稳定时不发回执，等列表完成首屏定位后再按可见区处理。
        const allMessages = this.chatTeamInfo?.msgList.getMessageList() ?? []
        const visibleMessages = allMessages.slice(this.listScrollStartPosition, this.listScrollEndPosition + 1)
        this.chatViewModel.getAndSendMessageReceipts(visibleMessages)
      }
    })
    .onHidden(() => {
      // 页面隐藏时设置为不可见
      this.chatViewModel.isPageVisible = false
      AudioPlayerManager.instance.stopPlayAll()
      // 与单聊页一致：录音中被隐藏时标记取消，并通知录音 View 停止（否则抬起丢失、录音不停）
      AudioRecordManager.instance.setCancelled(true)
      this.shouldStopRecord = true
    })
  }

  // 多行面板的引用栏：发送后立即清掉（断网时发送要等协议超时，不能跟着卡住），拦截时再放回
  private setMultiLineReply(replyMsg: NIMMessageInfo | undefined): void {
    this.replyMsg = replyMsg
    this.expandHeight = 150
    this.computeScrollHeight()
  }

  clearInput(clearInput?: boolean) {
    if (clearInput) {
      this.controller.deleteSpans()
    }
    this.collapsedMultiLineTitle = ''
    this.replyMsg = undefined
    this.bottomHeight = this.getSingleLineInputHeight()
    this.computeScrollHeight()
  }

  private resetMultiLineDraft() {
    this.clearPendingReplyTasks()
    this.multiLineInputViewInstance?.clearContent()
    this.multiLineTitle = ''
    this.multiLineBody = ''
    this.multiLineBodyNodes = []
    this.revokeMultiLineContent = ''
  }

  private exitMultiLineEditMode() {
    this.clearPendingReplyTasks()
    if (this.inputStyle === InputStyleType.Multiline) {
      this.inputStyle = InputStyleType.None
      this.expandHeight = 0
      this.bottomHeight = this.getSingleLineInputHeight()
      this.computeScrollHeight()
    }
  }

  private clearPendingReplyTasks() {
    if (this.singleLineFocusTask >= 0) {
      clearTimeout(this.singleLineFocusTask)
      this.singleLineFocusTask = -1
    }
    if (this.multiLineFocusTask >= 0) {
      clearTimeout(this.multiLineFocusTask)
      this.multiLineFocusTask = -1
    }
    if (this.multiLineReplyAitTask >= 0) {
      clearTimeout(this.multiLineReplyAitTask)
      this.multiLineReplyAitTask = -1
    }
  }

  private scheduleSingleLineFocus() {
    if (this.singleLineFocusTask >= 0) {
      clearTimeout(this.singleLineFocusTask)
    }
    this.singleLineFocusTask = setTimeout(() => {
      this.singleLineFocusTask = -1
      if (this.inputStyle === InputStyleType.Multiline || this.hideInput || this.showMultiSelect || this.bottomHeight <= 0) {
        return
      }
      try {
        this.getUIContext().getFocusController().requestFocus("chat_edit_input")
      } catch (e) {
        Logger.warn('ChatKitUI', `ChatTeamPage scheduleSingleLineFocus failed: ${e}`)
      }
    }, 100)
  }

  private scheduleMultiLineFocus() {
    if (this.multiLineFocusTask >= 0) {
      clearTimeout(this.multiLineFocusTask)
    }
    this.multiLineFocusTask = setTimeout(() => {
      this.multiLineFocusTask = -1
      if (this.inputStyle !== InputStyleType.Multiline || this.showMultiSelect || !this.multiLineInputViewInstance) {
        return
      }
      try {
        this.getUIContext().getFocusController().requestFocus("multiline_body_input")
      } catch (e) {
        Logger.warn('ChatKitUI', `ChatTeamPage scheduleMultiLineFocus failed: ${e}`)
      }
    }, 100)
  }

  private scheduleMultiLineReplyAit(senderId: string) {
    if (this.multiLineReplyAitTask >= 0) {
      clearTimeout(this.multiLineReplyAitTask)
    }
    this.multiLineReplyAitTask = setTimeout(() => {
      this.multiLineReplyAitTask = -1
      if (this.inputStyle !== InputStyleType.Multiline || !this.multiLineInputViewInstance) {
        return
      }
      if (!this.replyMsg || this.replyMsg.getDisplaySenderId() !== senderId) {
        return
      }
      this.multiLineInputViewInstance.addAitUserById(senderId)
    }, 50)
  }

  loadReplyInfo(msg: NIMMessageInfo, needAit: boolean) {
    this.replyMsg = msg
    this.clearPendingReplyTasks()
    const aitAccountId = resolveAvatarLongPressAitAccountId(msg.getDisplaySenderId(), ChatKitClient.getLoginUserId())
    // 多行模式下调整 expandHeight
    if (this.inputStyle === InputStyleType.Multiline) {
      this.expandHeight = 186
      this.computeScrollHeight()
      
      // 多行模式下添加 @（需要等待组件实例准备好）
      if (needAit && aitAccountId) {
        this.scheduleMultiLineReplyAit(aitAccountId)
      }
      
      this.scheduleMultiLineFocus()
      return
    }
    this.bottomHeight = this.getSingleLineInputHeight()
    this.computeScrollHeight()
    if (needAit && aitAccountId) {
      this.addAitUserById(aitAccountId)
    }
    this.scheduleSingleLineFocus()
  }

  /**
   * 【逐条转发】将多个消息逐条转发到多个会话中，并将留言发送到多个会话中
   */
  singleForwardMessage() {
    // 校验网络
    if (ErrorUtils.checkNetworkAndToast()) {
      this.forwardType = $r('app.string.chat_operation_single_forward')
      // 校验转发条数
      if (this.chatViewModel.selectMsgMap.size > singleMessageLimitCount) {
        let resourceManager = getContext(this).resourceManager
        NECommonUtils.showToast($r("app.string.chat_forward_limit", resourceManager.getStringSync(this.forwardType.id),
          singleMessageLimitCount))
        return
      }

      // 不可合并转发的消息列表
      let invalidMessages: NIMMessageInfo[] = []
      for (const message of this.chatViewModel.selectMsgMap.values()) {
        // 发送失败的消息不可转发
        // 语音消息不可转发
        // 话单消息不可转发
        // 远端反垃圾消息不可转发
        if (message.message.sendingState === V2NIMMessageSendingState.V2NIM_MESSAGE_SENDING_STATE_FAILED
          || message.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO
          || message.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL
          || message.isServerAntiSpam
        ) {
          invalidMessages.push(message)
          continue
        }
      }

      this.forwardMessageAction = async (selectedList: ConversationSelectModel[]) => {
        let selectMessage = this.chatViewModel.getSelectMessageList().map(msg => msg.message)
        selectMessage = selectMessage.sort((m1, m2) => {
          if (m1.createTime < m2.createTime) {
            return -1
          }
          if (m1.createTime > m2.createTime) {
            return 1
          }
          return 0
        })
        this.forwardMessages = selectMessage
        this.forwardConversations = selectedList
        this.currentConversationName = this.chatTeamInfo.team?.name
        this.isForwardDialogOpen = true
        this.forwardMessageDialog.open()
      }

      // 存在不可转发的消息：提示 + 取消勾选
      if (invalidMessages.length > 0) {
        this.invalidForwardFailureDialog?.open()
        this.invalidForwardDialogSureAction = () => {
          for (const invalidMessage of invalidMessages) {
            this.chatViewModel.removeSelectMessage(invalidMessage)
            invalidMessage.isSelectedMsg = false
          }
          if (this.chatViewModel.getSelectMessageSize() > 0) {
            this.pathStack.pushPath({
              name: RouteNames.CONVERSATION_SELECT_PAGE,
              param: new ConversationSelectParam([], conversationSelectLimitCount, this.forwardMessageAction)
            })
          }
        }
      } else {
        if (this.chatViewModel.getSelectMessageSize() > 0) {
          this.pathStack.pushPath({
            name: RouteNames.CONVERSATION_SELECT_PAGE,
            param: new ConversationSelectParam([], conversationSelectLimitCount, this.forwardMessageAction)
          })
        }
      }
    }
  }

  /**
   * 【合并转发】将多个消息合并为一条自定义消息，转发到多个会话中，并将留言发送到多个会话中
   */
  multiForwardMessage() {
    // 校验网络
    if (ErrorUtils.checkNetworkAndToast()) {
      this.forwardType = $r('app.string.chat_operation_multi_forward')
      // 校验转发条数
      if (this.chatViewModel.selectMsgMap.size > mergedMessageLimitCount) {
        let resourceManager = getContext(this).resourceManager
        NECommonUtils.showToast($r("app.string.chat_forward_limit", resourceManager.getStringSync(this.forwardType.id),
          mergedMessageLimitCount))
        return
      }

      // 计算层数（深度） depth
      let depth = 0
      // 不可合并转发的消息列表(1.发送失败的消息；2.转发层数超过 mergedMessageMaxDepth 的消息)
      const invalidMessages: NIMMessageInfo[] = []
      let invalidFail: boolean = false
      let invalidDepth: boolean = false
      for (const message of this.chatViewModel.selectMsgMap.values()) {
        // 发送失败的消息不可转发
        // 远端反垃圾消息不可转发
        if (message.message.sendingState === V2NIMMessageSendingState.V2NIM_MESSAGE_SENDING_STATE_FAILED
          || message.isServerAntiSpam
        ) {
          invalidMessages.push(message)
          invalidFail = true
          continue
        }

        // 解析消息中的 depth
        if (message.message.attachment) {
          let data = CustomMessageUtils.dataOfCustomMessage(message.message.attachment)
          if (data) {
            let dep = data["depth"] as number
            if (dep >= mergedMessageMaxDepth) {
              invalidMessages.push(message)
              invalidDepth = true
            } else if (dep >= depth) {
              depth = dep
            }
          }
        }
      }

      // 当前合并转发消息深度 + 1
      depth += 1

      this.forwardMessageAction = async (selectedList: ConversationSelectModel[]) => {
        let forwardMessages =
          await this.chatViewModel.mergeForwardMessage(this.chatViewModel.getSelectMessageList(), depth)
        if (forwardMessages) {
          this.forwardMessages = [forwardMessages]
        }
        this.forwardConversations = selectedList
        this.currentConversationName = this.chatTeamInfo.team?.name
        this.isForwardDialogOpen = true
        this.forwardMessageDialog.open()
      }

      // 存在不可转发的消息：提示 + 取消勾选
      if (invalidMessages.length > 0) {
        if (invalidFail) {
          this.invalidForwardFailureDialog?.open()
        } else if (invalidDepth) {
          this.invalidForwardDepthDialog?.open()
        }
        this.invalidForwardDialogSureAction = () => {
          for (const invalidMessage of invalidMessages) {
            this.chatViewModel.removeSelectMessage(invalidMessage)
            invalidMessage.isSelectedMsg = false
          }
          if (this.chatViewModel.getSelectMessageSize() > 0) {
            this.pathStack.pushPath({
              name: RouteNames.CONVERSATION_SELECT_PAGE,
              param: new ConversationSelectParam([], conversationSelectLimitCount, this.forwardMessageAction)
            })
          }
        }
      } else {
        if (this.chatViewModel.getSelectMessageSize() > 0) {
          this.pathStack.pushPath({
            name: RouteNames.CONVERSATION_SELECT_PAGE,
            param: new ConversationSelectParam([], conversationSelectLimitCount, this.forwardMessageAction)
          })
        }
      }
    }
  }

  /**
   * 查看消息详情，点击消息体查看或者点击被回复内容查看
   * @param msg 点击的消息
   * @param onlyShow 是否为只展示该消息，如果是则文本消息会直接弹窗展示，图片消息则只查看当前消息
   */

  showMessageDetail(msg: NIMMessageInfo | undefined, onlyShow?: boolean) {
    if (msg) {
      if (onlyShow &&
        (msg.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT || isMultiLineMessage(msg.message))) {
        this.textMessageDetailDialog = new CustomDialogController({
          builder: TextMessageDetailDialog({
            message: msg,
            onClose: () => {
              this.closeTextMessageDetailDialog()
            }
          }),
          cornerRadius: 0,
          alignment: DialogAlignment.Center,
          backgroundColor: Color.White,
          height: '100%',
          width: '100%',
          customStyle: true
        })
        this.textMessageDetailDialog.open()
      }
      if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
        this.showImageDetail(msg, onlyShow)
      } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
        downLoadAndOpenFile(msg, getContext(this), this.chatTeamInfo)
      } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
        this.showVideoDetail(msg)
      } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_LOCATION) {
        this.showLocationDetail(msg)
      } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
        if (onlyShow) {
          this.playAudioMessage(msg)
        }
      } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_CUSTOM) {
        const attachment = msg.message.attachment
        if (attachment) {
          const type = CustomMessageUtils.typeOfCustomMessage(attachment)
          if (type === mergedMessageCustomType) {
            let data = CustomMessageUtils.dataOfCustomMessage(attachment)
            if (data as MergedMessageAttachment) {
              this.pathStack.pushPath({
                name: RouteNames.MERGE_MESSAGE_DETAIL_PAGE,
                param: data as MergedMessageAttachment
              })
            }
          }
        }
      }
    }
  }

  playAudioMessage(msg: NIMMessageInfo) {
    if (msg.message.attachment) {
      let audioManager = AudioPlayerManager.instance
      audioManager.stopPlayAll()
      audioManager.avPlayerLive((msg.message.attachment as V2NIMMessageAudioAttachment).url ?? '')
    }
  }

  showDialogToDelete(messages: NIMMessageInfo[]) {
    AlertDialog.show(
      {
        title: $r('app.string.chat_msg_delete_dialog_title'),
        message: $r('app.string.chat_msg_delete_dialog_desc'),
        autoCancel: true,
        alignment: DialogAlignment.Bottom,
        gridCount: 4,
        offset: { dx: 0, dy: -20 },
        primaryButton: {
          value: $r('app.string.chat_msg_dialog_cancel'),
          action: () => {
          }
        },
        secondaryButton: {
          enabled: true,
          defaultFocus: true,
          style: DialogButtonStyle.HIGHLIGHT,
          value: $r('app.string.chat_msg_dialog_sure'),
          action: () => {
            this.chatViewModel.deleteMessageList(messages)
            this.showMultiSelect = false
            // 退出多选模式后，如果是多行输入模式，恢复 bottomHeight
            if (this.inputStyle === InputStyleType.Multiline) {
              this.bottomHeight = 0
            }
          }
        }
      }
    )
  }

  showDialogToRevoke(message: NIMMessageInfo) {
    AlertDialog.show(
      {
        title: $r('app.string.chat_msg_revoke_dialog_title'),
        message: $r('app.string.chat_msg_revoke_dialog_desc'),
        autoCancel: true,
        alignment: DialogAlignment.Bottom,
        gridCount: 4,
        offset: { dx: 0, dy: -20 },
        primaryButton: {
          value: $r('app.string.chat_msg_dialog_cancel'),
          action: () => {
            Logger.info('ChatKitUI', 'Callback when the first button is clicked')
          }
        },
        secondaryButton: {
          enabled: true,
          defaultFocus: true,
          style: DialogButtonStyle.HIGHLIGHT,
          value: $r('app.string.chat_msg_dialog_sure'),
          action: () => {
            Logger.info('ChatKitUI', 'Callback when the second button is clicked')
            this.chatViewModel.revokeMessage(message)
          }
        }
      }
    )
  }

  goToTeamSettingPage(pathStack: NavPathStack) {
    if (this.showMultiSelect) {
      this.chatViewModel.clearSelectMessage()
      this.showMultiSelect = false
      // 退出多选模式后，如果是多行输入模式，恢复 bottomHeight
      if (this.inputStyle === InputStyleType.Multiline) {
        this.bottomHeight = 0
      }
    } else {
      pathStack.pushPath({
        name: RouteNames.TEAM_SETTING_PAGE,
        param: this.chatTeamInfo.team?.teamId
      })
    }
    this.controller.stopEditing()
  }

  onPageHide(): void {
    this.chatViewModel.clearUnreadCount()
  }

  /**
   * 计算此时的 this.chatTeamInfo.isReceiveMsg 中有多少应该被记录成 newMessageCount 增加的
   * 满足以下条件的才允许添加：
   * 1. conversationId 为当前会话
   * 2. 发送者不是自己
   * @returns
   */
  private addNewMessageCount(): void {
    for (const message of this.chatTeamInfo.isReceiveMsg.messages) {
      if (message.conversationId === this.conversationId
        && message.senderId != ChatKitClient.getLoginUserId()
      ) {
        this.newMessageMap.set(message.messageClientId, message)
        this.newMessageCount = this.newMessageMap.length
      }
    }
  }

  /**
   * 撤回情况下，需要从 newMessage 里面去掉
   */
  private subNewMessageCount(): void {
    for (const message of this.chatTeamInfo.isReceiveMsg.messages) {
      if (message.conversationId === this.conversationId
        && message.senderId != ChatKitClient.getLoginUserId()
      ) {
        this.newMessageMap.remove(message.messageClientId)
        this.newMessageCount = this.newMessageMap.length
      }
    }
  }

  /**
   * 清理 newMessageCount 和 newMessageMap
   */
  private clearNewMessageCount(): void {
    this.newMessageMap.clear()
    this.newMessageCount = 0
  }

  aboutToDisappear(): void {
    this.avoidAreaWindow?.off('avoidAreaChange', this.avoidAreaListener)
    this.avoidAreaWindow = undefined
    adaptiveWindowManager.state.unsubscribe(this.adaptiveWindowListener)
    MessageTranslationService.instance.removeTranslationFinishedListener(this.translationFinishedListener)
    this.chatViewModel.clearUnreadCount()
    this.chatViewModel.onOperateMessageInvalid = undefined
    this.chatViewModel.onDestroy()
    AudioPlayerManager.instance.dispose().catch((error: Error) => {
      Logger.error('ChatKitUI', 'net ease dispose audio player failed', error)
    })
    // 不清空进程级 TeamMemberCache：群成员页/搜索页等消费方可能仍在使用同一份缓存，
    // 缓存按 teamId 由 intTeamInfo 切换，页面退出不需要（也不应该）整体清空。
    
    // 清空多行输入框状态（退出聊天页面时）
    this.multiLineTitle = ''
    this.multiLineBody = ''
    this.expandHeight = 0
    this.inputStyle = InputStyleType.None
  }
}

// 跳转页面入口函数
@Builder
export function ChatTeamPageBuilder() {
  ChatTeamPage()
}
