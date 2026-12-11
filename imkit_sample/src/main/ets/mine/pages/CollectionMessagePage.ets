/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import {
  CommonEmptyResult,
  DoubleAlertDialog,
  ImagesIndexModel,
  ImageViewDialog,
  Logger,
  NavigationBackBuilder,
  NECommonUtils,
  VideoViewerDialog
, RouteNames } from '@nimkit/common';
import { V2NIMMessageType } from '@nimsdk/base';
import pasteboard from '@ohos.pasteboard';
import {
  ConversationSelectModel,
  ConversationSelectParam,
  conversationSelectLimitCount,
  CustomMessageUtils,
  ErrorUtils,
  getMultiLineBody,
  getMultiLineTitle,
  isMultiLineMessage,
  MergedMessageAttachment,
  mergedMessageCustomType
} from '@nimkit/chatkit';
import {
  AudioPlayerManager,
  DeviceUtils,
  downLoadAndOpenFile,
  ForwardMessageDialog,
  getMessageVideoRatio,
  getMessageVideoUrl,
  NEEmojiManager,
  NIMMessageInfo,
  showLocationDetail,
  TextMessageDetailDialog
} from '@nimkit/chatkit_ui';
import { CollectionMessageViewModel } from '../viewmodel/CollectionMessageViewModel';
import { CollectionMessageModel } from '../model/CollectionMessageModel';
import { CollectionMessageComponent } from '../view/CollectionMessageComponent';
import { common } from '@kit.AbilityKit';

@CustomDialog
export struct CollectionMoreActionDialog {
  @BuilderParam collectionMessageModel: CollectionMessageModel
  @BuilderParam dialogHeight: number
  @BuilderParam forwardMessageAction?: (message: NIMMessageInfo) => void
  @BuilderParam deleteCollectionMessage?: () => void
  controller?: CustomDialogController
  copyMessage = () => {
    let copyText = this.collectionMessageModel.message?.message.text ?? ''
    if (this.collectionMessageModel.message && isMultiLineMessage(this.collectionMessageModel.message.message)) {
      const title = getMultiLineTitle(this.collectionMessageModel.message.message)
      const body = getMultiLineBody(this.collectionMessageModel.message.message)
      copyText = title && body ? `${title}\n${body}` : (title || body)
    }
    const copyData =
      pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, copyText)
    pasteboard.getSystemPasteboard().setData(copyData).then(() => {
      NECommonUtils.showToast($r('app.string.copy_success'))
      this.cancel()
    })
  }
  forwardMessage = () => {
    if (this.collectionMessageModel.message) {
      this.forwardMessageAction?.(this.collectionMessageModel.message)
    }
    this.cancel()
  }
  cancel = () => {
    this.controller?.close()
  }

  build() {
    Column() {
      Column() {
        Text($r("app.string.chat_operation_delete"))
          .fontSize(14)
          .fontColor("#E6605C")
          .textAlign(TextAlign.Center)
          .height(42)
          .width('100%')
          .onClick(this.deleteCollectionMessage)

        if (this.collectionMessageModel.message &&
          (this.collectionMessageModel.message.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT ||
          isMultiLineMessage(this.collectionMessageModel.message.message))) {
          Row()
            .height(1)
            .width('100%')
            .backgroundColor("#EFF1F4")

          Text($r("app.string.chat_operation_copy"))
            .fontSize(14)
            .fontColor("#333333")
            .textAlign(TextAlign.Center)
            .height(42)
            .width('100%')
            .onClick(this.copyMessage)
        }

        if (this.collectionMessageModel.message?.message.messageType !== V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO &&
          this.collectionMessageModel.message?.message.messageType !== V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
          Row()
            .height(1)
            .width('100%')
            .backgroundColor("#EFF1F4")

          Text($r("app.string.chat_operation_forward"))
            .fontSize(14)
            .fontColor("#333333")
            .textAlign(TextAlign.Center)
            .height(42)
            .width('100%')
            .onClick(this.forwardMessage)
        }
      }
      .height(this.dialogHeight)
      .width('100%')
      .backgroundColor(Color.White)
      .borderRadius(12)
      .margin({ left: 12, right: 12 })

      Column() {
        Text($r('app.string.mine_edit_cancel'))
          .fontSize(14)
          .fontColor("#333333")
          .textAlign(TextAlign.Center)
          .height(42)
          .width('100%')
          .onClick(this.cancel)
      }
      .height(42)
      .width('100%')
      .backgroundColor(Color.White)
      .borderRadius(12)
      .margin({ top: 10, left: 12, right: 12 })

    }
    .height(this.dialogHeight + 52)
    .backgroundColor(Color.Transparent)
  }
}

@ComponentV2
export struct CollectionMessagePage {
  pathStack: NavPathStack = new NavPathStack()
  viewModel: CollectionMessageViewModel = new CollectionMessageViewModel();
  conversationId: string = '';
  @Local imagesIndexModel?: ImagesIndexModel
  @Local currentImageIndex: number = 0
  imageViewerDialog: CustomDialogController = new CustomDialogController({
    builder: ImageViewDialog({
      imagesIndexModel: this.imagesIndexModel
    }),
    cornerRadius: 0,
    alignment: DialogAlignment.Center,
    backgroundColor: Color.Black,
    backgroundBlurStyle: BlurStyle.NONE,
    height: '100%',
    width: '100%',
    customStyle: true,
  })
  @Local videoFileUrl?: string
  @Local videoRatio?: number
  videoViewerDialog: CustomDialogController = new CustomDialogController({
    builder: VideoViewerDialog({
      videoUrl: this.videoFileUrl,
      videoRatio: this.videoRatio
    }),
    cornerRadius: 0,
    alignment: DialogAlignment.Center,
    backgroundColor: Color.Black,
    backgroundBlurStyle: BlurStyle.NONE,
    height: '100%',
    width: '100%',
    customStyle: true
  })
  // 页面自身宽度即详情区宽度，用于限制消息详情只占右栏
  private pageWidth: number = 0
  @Local tapCollectionMessage?: CollectionMessageModel
  @Local collectionMoreActionDialogHeight: number = 42
  @Local forwardMessages: NIMMessageInfo[] = []
  @Local forwardConversations: ConversationSelectModel[] = []
  @Local currentConversationName?: string
  forwardMessageDialog = new CustomDialogController({
    builder: ForwardMessageDialog({
      conversationList: this.forwardConversations,
      currentConversationName: this.currentConversationName,
      sendForwardMsg: (text: string | undefined) => {
        this.viewModel.forwardMessage(this.forwardMessages, this.forwardConversations, text)
      }
    }),
    cornerRadius: 14,
    backgroundColor: Color.White,
    height: 250,
    width: 276,
  })
  deleteAlertSureAction = () => {
    if (ErrorUtils.checkNetworkAndToast() && this.tapCollectionMessage?.collection) {
      this.viewModel.deleteCollectionMessage(this.tapCollectionMessage)
    }
  }
  deleteAlertDialog?: CustomDialogController = new CustomDialogController({
    builder: DoubleAlertDialog({
      title: $r('app.string.chat_team_error_tip_title'),
      message: $r('app.string.mine_remove_collection_tip'),
      sureAction: this.deleteAlertSureAction
    }),
    cornerRadius: 14,
    backgroundColor: Color.White,
    height: 140,
    width: 270,
  })
  forwardMessageClick = () => {
    if (ErrorUtils.checkNetworkAndToast()) {
      this.pathStack.pushPath({
        name: RouteNames.CONVERSATION_SELECT_PAGE,
        param: new ConversationSelectParam([], conversationSelectLimitCount, this.forwardMessageAction)
      })
    }
  }
  deleteCollectionMessage = async () => {
    this.deleteAlertDialog?.open()
    this.collectionMoreActionDialog.close()
  }
  collectionMoreActionDialog: CustomDialogController = new CustomDialogController({
    builder: CollectionMoreActionDialog({
      collectionMessageModel: this.tapCollectionMessage,
      dialogHeight: this.collectionMoreActionDialogHeight,
      forwardMessageAction: this.forwardMessageClick,
      deleteCollectionMessage: this.deleteCollectionMessage
    }),
    cornerRadius: 0,
    alignment: DialogAlignment.Bottom,
    backgroundColor: Color.Transparent,
    backgroundBlurStyle: BlurStyle.NONE,
  })
  private textMessageDetailDialog?: CustomDialogController = undefined

  private openTextMessageDetailDialog(): void {
    this.textMessageDetailDialog = new CustomDialogController({
      builder: TextMessageDetailDialog({
        panelWidth: this.pageWidth,
        message: this.tapCollectionMessage?.message
      }),
      cornerRadius: 0,
      // customStyle 模式下弹窗区域铺满整屏，宽度由内容按 panelWidth 决定，这里只需贴右侧
      alignment: DialogAlignment.CenterEnd,
      backgroundColor: Color.White,
      height: '100%',
      customStyle: true
    })
    this.textMessageDetailDialog.open()
  }

  private listScroller: Scroller = new Scroller()
  private scrollIndex: number = 0
  // 语音由全局播放器承载且消息项消失不停播，停播只能由页面隐藏/销毁兜住
  private audioStoppedOnLeave: boolean = false

  private stopAudioPlaybackOnLeave(): void {
    if (this.audioStoppedOnLeave) {
      return
    }
    this.audioStoppedOnLeave = true
    AudioPlayerManager.instance.stopPlayAll().catch((err: Error) => {
      Logger.warn('CollectionMessagePage', 'stop audio playback on leave failed', err)
    })
  }

  @Monitor("viewModel.topInsert")
  scrollToTop() {
    if (this.scrollIndex === 0) {
      this.listScroller.scrollToIndex(0)
    }
    this.viewModel.topInsert = false
  }

  forwardMessageAction = (selectedList: ConversationSelectModel[]) => {
    if (this.tapCollectionMessage?.message) {
      this.forwardMessages = [this.tapCollectionMessage.message]
      this.forwardConversations = selectedList
      this.forwardMessageDialog.open()
    }
  }

  getMoreActionDialogHeight(message?: NIMMessageInfo): number {
    let height = 42
    if (message && (message.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT ||
      isMultiLineMessage(message.message))) {
      height += 43
    }
    if (message?.message.messageType !== V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
      height += 43
    }
    return height
  }

  aboutToAppear(): void {
    NEEmojiManager.instance.setup();
    DeviceUtils.rootDirPath = getContext(this).filesDir
  }

  async requestChatData() {
    this.viewModel.getCollectionMessageList()
  }

  async showImageDetail(msg?: NIMMessageInfo) {
    try {
      const imageModel = await this.viewModel.getMessageImageUrls(msg)
      this.imagesIndexModel = imageModel
      this.imageViewerDialog.open()
    } catch (err) {
      console.log(err)
    }
  }

  showVideoDetail(msg: NIMMessageInfo) {
    //点击视频消息前关闭所有音频
    AudioPlayerManager.instance.stopPlayAll()
    this.videoFileUrl = getMessageVideoUrl(msg)
    this.videoRatio = getMessageVideoRatio(msg)
    if (this.videoFileUrl) {
      this.videoViewerDialog.open()
    }
  }

  private onItemClick = (item: CollectionMessageModel, msg: NIMMessageInfo | undefined) => {
    this.tapCollectionMessage = item
    this.tapCollectionMessage = item
    if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
      this.showImageDetail(msg)
    } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
      downLoadAndOpenFile(msg, getContext(this))
    } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
      this.showVideoDetail(msg)
    } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
      this.openTextMessageDetailDialog()
    } else if (msg && isMultiLineMessage(msg.message)) {
      this.openTextMessageDetailDialog()
    } else if (msg?.message.messageType === V2NIMMessageType.V2NIM_MESSAGE_TYPE_LOCATION) {
      showLocationDetail(msg, getContext(this) as common.UIAbilityContext)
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

  @Builder
  build() {
    NavDestination() {
      NavigationBackBuilder({
        title: $r("app.string.chat_operation_collection"),
        backgroundColor: '#EFF1F4',
        leftButtonAction: () => {
          this.pathStack.pop()
        },
      })
      if (this.viewModel.collectionListEmpty) {
        CommonEmptyResult({
          tips: $r('app.string.mine_collection_empty')
        })
          .margin({
            top: 56 + 74,
          })
      }
      RelativeContainer() {
        List({ space: 12, scroller: this.listScroller }) {
          ForEach(this.viewModel.collectionList, (item: CollectionMessageModel) => {
            ListItem() {
              CollectionMessageComponent({
                collection: item,
                onMessageClick: {
                  onItemClick: (_event: ClickEvent, msg: NIMMessageInfo | undefined): void => this.onItemClick(item, msg)
                },
                onMoreButtonClick: (_event: ClickEvent, msg: NIMMessageInfo | undefined) => {
                  this.tapCollectionMessage = item
                  this.collectionMoreActionDialogHeight = this.getMoreActionDialogHeight(msg)
                  this.collectionMoreActionDialog.open()
                },
              })
            }
          }, (item: CollectionMessageModel) => item.message?.message.messageClientId)
        }
        .id("collectionPageListView")
        .cachedCount(20)
        .padding({ bottom: 56 })
        .maintainVisibleContentPosition(true)
        .alignRules({
          left: { anchor: "__container__", align: HorizontalAlign.Start },
          right: { anchor: "__container__", align: HorizontalAlign.End },
          top: { anchor: "__container__", align: VerticalAlign.Top },
        })
        .width('100%')
        .height('100%')
        .onScrollIndex((start: number) => {
          this.scrollIndex = start
        })
        .listDirection(Axis.Vertical)
        .onReachEnd(() => {
          if (this.viewModel.collectionList &&
            this.viewModel.collectionList.length > 0 &&
            !this.viewModel.isFinished) {
            this.viewModel.getCollectionMessageList()
          }
        })
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        this.pageWidth = Number(newArea.width)
      })
    }
    .hideTitleBar(true)
    .backgroundColor('#EFF1F4')
    .onShown(() => {
      this.audioStoppedOnLeave = false
    })
    .onHidden(() => {
      // 收藏列表被其它页面盖住时也要停播
      this.stopAudioPlaybackOnLeave()
    })
    .onReady((context: NavDestinationContext) => {
      this.pathStack = context.pathStack
      let param = this.pathStack.getParamByName("CollectionMessagePage") as string[];
      if (param.length > 0) {
        this.conversationId = param[0];
        this.requestChatData();
      } else {
        this.pathStack.removeByName("CollectionMessagePage")
      }
    })
  }

  aboutToDisappear(): void {
    // 页面销毁（返回上一页）时同样要停播
    this.stopAudioPlaybackOnLeave()
    this.viewModel.onDestroy()
  }
}

// 跳转页面入口函数
@Builder
export function CollectionMessagePageBuilder() {
  CollectionMessagePage()
}
