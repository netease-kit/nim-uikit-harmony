/*
 *  Copyright (c) 2022 NetEase, Inc. All rights reserved.
 *  Use of this source code is governed by a MIT license that can be
 *  found in the LICENSE file.
 */

import { Logger, resolveContextAction, resolveImageRotationFromFile } from '@nimkit/common';
import { fileUri } from '@kit.CoreFileKit';
import { EmojiParseType, NEEmojiParseResult } from '../manager/NEEmojiManager'
import {
  V2NIMConversationType,
  V2NIMMessageAIStatus,
  V2NIMMessageCallAttachment,
  V2NIMMessageFileAttachment,
  V2NIMMessageLocationAttachment,
  V2NIMMessageType
} from '@nimsdk/base'
import {
  buildAitDisplayText,
  formatVideoDuration,
  getAitNodes,
  getCallMessageIcon,
  getCallMessageText,
  getFileMessageIcon,
  getFileMessageName,
  getFileMessageSize,
  getImageHeight,
  getImageWidth,
  getReplyMessageText,
  getVideoDuration,
  getVideoMessageThumbnail,
  getVideoMessageUrl,
  parseMessageText,
  parseReplyMessageUserInfo,
  parseText,
  sliceMessageText
} from '../common/MessageHelper'
import { NIMMessageInfo } from '../model/NIMMessageInfo'
import { MessageItemClick } from './MessageItemClick'
import { MessageAudioItemView } from '../view/MessageAudioItemView'
import { image } from '@kit.ImageKit'
import { staticMap } from '@kit.MapKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { ChatAitNode } from '../model/ChatAitNode'
import { ChatKitClient, getMultiLineBody, getMultiLineTitle, IMKitConfigCenter, MergedMessageAttachment, NEFriendUserCache } from '@nimkit/chatkit'
import { ChatInfo } from '../model/ChatInfo'
import { NECommonUtils } from '@nimkit/common'
import { Markdown, MarkdownSelectable, markConfig } from '@nimkit/markdown'
import { ChatKitUIClient } from '../ChatKitUIClient'
import { http } from '@kit.NetworkKit'
import { common } from '@kit.AbilityKit'
import { parseTextWithLinks, TextNode, TextNodeType, LinkInfo, LinkType } from '../utils/TextNodeParser'
import { LinkClickUtils } from '../utils/LinkClickUtils'
import { MessageTranslationService } from '../service/translation/MessageTranslationService'
import { linkifyExtension } from '../utils/MarkdownLinkifyExtension'
import {
  AISearchTextRenderUnit,
  getRenderedTextLength,
  getMultiLineAISearchText,
  normalizeRenderedSelectionRange
} from '../aisearchkit/AISearchMenuUtils'

const AI_SEARCH_MARKDOWN_SELECT_DEBUG_TAG = 'AISearchMarkdownSelect'
let aiMarkdownLinkifyRegistered = false

function openNestedContextAction(event: MouseEvent, action?: (event: MouseEvent) => void): void {
  const decision = resolveContextAction(event.button, event.action, true)
  if (!decision.open) {
    return
  }
  if (decision.stopPropagation) {
    event.stopPropagation()
  }
  action?.(event)
}

export function getMessageBackgroundColor(message: NIMMessageInfo | undefined,
  fallback: ResourceColor, hasReaction: boolean = false): ResourceColor {
  if (message?.getMessageType() === V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE && !hasReaction) {
    return Color.Transparent
  }
  return fallback
}

function debugAISearchMarkdownSelect(message: string): void {
  Logger.info('ChatKitUI', `[${AI_SEARCH_MARKDOWN_SELECT_DEBUG_TAG}] ${message}`)
}

function ensureAIMarkdownLinkifyRegistered(): void {
  if (aiMarkdownLinkifyRegistered) {
    return
  }
  markConfig.addPlugin([linkifyExtension])
  aiMarkdownLinkifyRegistered = true
}

function getEmojiRenderUnits(text: string): AISearchTextRenderUnit[] {
  const units: AISearchTextRenderUnit[] = []
  parseMessageText(text)?.forEach((item: NEEmojiParseResult) => {
    if (item.type === EmojiParseType.emoji && item.emoji?.tag) {
      units.push({
        sourceStart: item.startIndex,
        sourceLength: item.emoji.tag.length,
        renderLength: 1
      })
    }
  })
  return units
}


/** 按最长边 350 解码缩略图，避免全尺寸 PixelMap 常驻内存 */
async function decodeThumbPixelMap(source: image.ImageSource): Promise<image.PixelMap> {
  const info = await source.getImageInfo()
  const w = info.size.width
  const h = info.size.height
  const longest = Math.max(w, h)
  if (longest <= 350) {
    return source.createPixelMap()
  }
  const scale = 350 / longest
  return source.createPixelMap({
    desiredSize: { width: Math.max(1, Math.round(w * scale)), height: Math.max(1, Math.round(h * scale)) }
  })
}
@ComponentV2
struct AIMarkdownText {
  @Param
  content: string = ''
  @Param
  selecting: boolean = false
  private context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext
  @Event
  onSelectionChange?: (text: string, start: number, end: number) => void

  @Monitor('content', 'selecting')
  onMarkdownStateChange(): void {
    debugAISearchMarkdownSelect(`AIMarkdownText state contentLength=${this.content.length} selecting=${this.selecting}`)
  }

  aboutToAppear(): void {
    ensureAIMarkdownLinkifyRegistered()
    markConfig.registerLinkClick = (url?: string) => {
      this.onLinkClick(url)
    }
    debugAISearchMarkdownSelect(`AIMarkdownText appear contentLength=${this.content.length} selecting=${this.selecting}`)
  }

  private onLinkClick(url?: string): void {
    if (!url) {
      return
    }
    let linkText = url
    let linkType = LinkType.URL
    if (url.startsWith('mailto:')) {
      linkText = url.replace('mailto:', '')
      linkType = LinkType.EMAIL
    } else if (url.startsWith('tel:')) {
      linkText = url.replace('tel:', '')
      linkType = LinkType.PHONE
    }
    const linkInfo: LinkInfo = { type: linkType, text: linkText, url: url, start: 0, end: linkText.length }
    LinkClickUtils.handleLinkClick(this.context, linkInfo)
  }

  build() {
    if (this.selecting) {
      MarkdownSelectable({
        content: this.content,
        textLineSpace: 6,
        fontStyle: {
          fontColor: $r('app.color.color_chat_title'),
          fontSize: $r('app.float.chat_message_text_font_size')
        },
        selectable: true,
        selecting: this.selecting,
        onSelectionChange: this.onSelectionChange,
        onLinkClick: (url?: string) => {
          this.onLinkClick(url)
        }
      })
    } else {
      Markdown({
        content: this.content,
        textLineSpace: 6,
        fontStyle: {
          fontColor: $r('app.color.color_chat_title'),
          fontSize: $r('app.float.chat_message_text_font_size')
        }
      })
    }
  }
}

@ComponentV2
export struct messageContent {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  @BuilderParam
  chatInfo: ChatInfo | undefined
  @Param
  aiSearchSelectingMessageId: string = ''
  @Param
  aiSearchSelectingTranslation: boolean = false
  @Param
  aiSearchSelectionStart: number = 0
  @Param
  aiSearchSelectionEnd: number = 0
  @Param
  showReaction: boolean = false

  private isAIStreamResponseMessage(): boolean {
    return this.message.isAiStreamMessage() &&
      this.message.message.aiConfig?.aiStatus === V2NIMMessageAIStatus.V2NIM_MESSAGE_AI_STATUS_RESPONSE
  }

  build() {
    if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
      if (!this.isAIStreamResponseMessage()) {
        textBuilder({
          message: this.message,
          onMessageClick: this.onMessageClick,
          chatInfo: this.chatInfo,
          aiSearchSelectingMessageId: this.aiSearchSelectingMessageId,
          aiSearchSelectingTranslation: this.aiSearchSelectingTranslation,
          aiSearchSelectionStart: this.aiSearchSelectionStart,
          aiSearchSelectionEnd: this.aiSearchSelectionEnd
        });
      } else {
        richTextBuilder({
          message: this.message,
          onMessageClick: this.onMessageClick,
          chatInfo: this.chatInfo,
          aiSearchSelectingMessageId: this.aiSearchSelectingMessageId,
          aiSearchSelectingTranslation: this.aiSearchSelectingTranslation,
          aiSearchSelectionStart: this.aiSearchSelectionStart,
          aiSearchSelectionEnd: this.aiSearchSelectionEnd
        });
      }
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_LOCATION) {
      locationBuilder({ message: this.message, onMessageClick: this.onMessageClick })
        // 与标记/收藏列表一致：消息体最宽 chat_saved_message_card_max_width(300vp)，避免宽屏下卡片撑满整行。
        // 必须同时给出确定的宽度：只给 maxWidth 时节点仍是 wrapContent，内部地图图片的 100%
        // 会按未收敛的可用宽度计算，图片从卡片右侧溢出（与 73480 pin 列表的修法一致）。
        .width('100%')
        .constraintSize({ maxWidth: $r('app.float.chat_saved_message_card_max_width') });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
      imageBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
      videoBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
      fileBuilder({ message: this.message, onMessageClick: this.onMessageClick })
        // 与标记/收藏列表一致：消息体最宽 chat_saved_message_card_max_width(300vp)，避免宽屏下卡片撑满整行。
        // 必须同时给出确定的宽度：只给 maxWidth 时节点仍是 wrapContent，卡片内部按「未收敛的可用宽度」
        // 排版（文件名所在的 70% 列会超过上限），文件名会画到气泡外面。
        .width('100%')
        .constraintSize({ maxWidth: $r('app.float.chat_saved_message_card_max_width') });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
      MessageAudioItemView({
        message: this.message,
        onMessageClick: this.onMessageClick,
        showReactionBackground: this.showReaction
      });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
      callBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CUSTOM) {
      if (this.message.isMultiLineMsg) {
        multiLineMessageBuilder({
          message: this.message,
          onMessageClick: this.onMessageClick,
          chatInfo: this.chatInfo,
          aiSearchSelectingMessageId: this.aiSearchSelectingMessageId,
          aiSearchSelectingTranslation: this.aiSearchSelectingTranslation,
          aiSearchSelectionStart: this.aiSearchSelectionStart,
          aiSearchSelectionEnd: this.aiSearchSelectionEnd
        })
      } else if (this.message.isMergeMsg) {
        mergedMessageBuilder({ message: this.message, onMessageClick: this.onMessageClick })
        // 与标记/收藏列表一致：消息体最宽 chat_saved_message_card_max_width(300vp)，避免宽屏下卡片撑满整行。
        // 同样要给出确定宽度：窄分栏（单屏/双屏）下只给 maxWidth 会让卡片按整行宽度排版，
        // 卡片比气泡列还宽，右侧顶到发送方头像上。
        .width('100%')
        .constraintSize({ maxWidth: $r('app.float.chat_saved_message_card_max_width') })
      } else {
        unknownBuilder({ message: this.message, onMessageClick: this.onMessageClick });
      }
    } else {
      unknownBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    }
  }
}


@ComponentV2
export struct pinMessageContent {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick?: MessageItemClick

  build() {
    if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
      pinTextBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_LOCATION) {
      pinLocationBuilder({ message: this.message, onMessageClick: this.onMessageClick })
        .width('80%')
        .constraintSize({ maxWidth: $r('app.float.chat_saved_message_card_max_width') })
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
      imageBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
      videoBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
      fileBuilder({ message: this.message, onMessageClick: this.onMessageClick })
        .width('80%')
        .constraintSize({ maxWidth: $r('app.float.chat_saved_message_card_max_width') })
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
      MessageAudioItemView({ message: this.message, onMessageClick: this.onMessageClick, isReceiveStyle: true });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
      callBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CUSTOM) {
      if (this.message.isMultiLineMsg) {
        multiLineMessageBuilder({ message: this.message, onMessageClick: this.onMessageClick, isPinCollectionMode: true })
      } else if (this.message.isMergeMsg) {
        mergedMessageBuilder({ message: this.message, onMessageClick: this.onMessageClick })
          .width('80%')
          .constraintSize({ maxWidth: $r('app.float.chat_saved_message_card_max_width') })
      } else {
        unknownBuilder({ message: this.message, onMessageClick: this.onMessageClick });
      }
    } else {
      unknownBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    }
  }
}

@ComponentV2
export struct memberHistoryMessageContent {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick?: MessageItemClick

  build() {
    if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_TEXT) {
      historyTextBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_LOCATION) {
      pinLocationBuilder({ message: this.message, onMessageClick: this.onMessageClick })
        .width('80%')
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_IMAGE) {
      imageBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_VIDEO) {
      videoBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_FILE) {
      fileBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_AUDIO) {
      MessageAudioItemView({ message: this.message, onMessageClick: this.onMessageClick, isReceiveStyle: true });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
      callBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    } else if (this.message.getMessageType() == V2NIMMessageType.V2NIM_MESSAGE_TYPE_CUSTOM) {
      if (this.message.isMultiLineMsg) {
        multiLineMessageBuilder({ message: this.message, onMessageClick: this.onMessageClick })
      } else if (this.message.isMergeMsg) {
        mergedMessageBuilder({ message: this.message, onMessageClick: this.onMessageClick }).width('80%')
      } else {
        unknownBuilder({ message: this.message, onMessageClick: this.onMessageClick });
      }
    } else {
      unknownBuilder({ message: this.message, onMessageClick: this.onMessageClick });
    }
  }
}

/**
 * 富文本消息（换行消息）渲染组件
 * 消息类型为 type=102 的自定义消息
 *
 * 链接高亮规则（按冒烟用例 108/109）：
 * - 标题：不做链接高亮，作为普通文本显示（加粗）
 * - 正文：支持链接（邮箱、URL、电话）识别和高亮，可点击
 */
@ComponentV2
export struct multiLineMessageBuilder {
  @Require @Param
  message: NIMMessageInfo
  @Param
  onMessageClick: MessageItemClick | undefined = undefined
  @Param
  chatInfo: ChatInfo | undefined = undefined
  /**
   * 是否为列表模式（Pin/Collection 列表）
   * 列表模式下：标题最多 1 行，标题+正文一共最多 3 行
   */
  @Param
  isPinCollectionMode: boolean = false
  @Param
  aiSearchSelectingMessageId: string = ''
  @Param
  aiSearchSelectingTranslation: boolean = false
  @Param
  aiSearchSelectionStart: number = 0
  @Param
  aiSearchSelectionEnd: number = 0
  private mouseSelectionArea: Area | undefined = undefined
  private context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext

  /**
   * 处理链接点击
   */
  private onLinkClick(linkInfo: LinkInfo) {
    LinkClickUtils.handleLinkClick(this.context, linkInfo)
  }

  /**
   * 处理回复消息点击
   */
  private onReplyClick(event: ClickEvent) {
    this.onMessageClick?.onReplyClick?.(event, this.message.replyMsg)
  }

  private getMultiLineTitleText(): string {
    return getMultiLineTitle(this.message.message)
  }

  private getMultiLineBodyText(): string {
    return getMultiLineBody(this.message.message)
  }

  private getSelectableMultiLineText(): string {
    return getMultiLineAISearchText(this.getMultiLineBodyText())
  }

  private isSelectingMultiLineText(): boolean {
    return !this.isPinCollectionMode && this.aiSearchSelectingMessageId.length > 0 &&
      this.aiSearchSelectingMessageId === this.message.getMessageClientId() &&
      !this.aiSearchSelectingTranslation
  }

  private getSelectableMultiLineTextLength(): number {
    const text = this.getSelectableMultiLineText()
    return getRenderedTextLength(text, getEmojiRenderUnits(text))
  }

  private handleMultiLineTextSelectionChange(selectionStart: number, selectionEnd: number): void {
    const text = this.getSelectableMultiLineText()
    const range = normalizeRenderedSelectionRange(text, getEmojiRenderUnits(text), selectionStart, selectionEnd)
    this.onMessageClick?.onTextSelectionChange?.(this.message, text, range[0], range[1], false)
  }

  private handleMouseMultiLineSelection(start: number, end: number, area: Area): void {
    const text = this.getSelectableMultiLineText()
    const range = normalizeRenderedSelectionRange(text, getEmojiRenderUnits(text), start, end)
    this.onMessageClick?.onMouseTextSelection?.(this.message, text, range[0], range[1], false, area, start, end)
  }

  @Builder
  private EmptySelectionMenu() {
    Blank()
      .width(1)
      .height(1)
      .opacity(0)
  }

  @Builder
  private MultiLineTitleContent(title: string) {
    ForEach(parseMessageText(title) ?? [], (item: NEEmojiParseResult) => {
      if (item.text) {
        Span(item.text)
          .fontWeight(FontWeight.Bold)
          .fontSize($r('app.float.chat_message_text_font_size'))
          .fontColor($r('app.color.color_chat_title'))
      } else if (item.emoji) {
        ImageSpan($rawfile(`emoji/${item.emoji.file}`))
          .width(18)
          .height(18)
          .objectFit(ImageFit.Fill)
          .verticalAlign(ImageSpanAlignment.CENTER)
      }
    })
  }

  @Builder
  private MultiLineBodyContent(body: string) {
    ForEach(parseMessageText(body) ?? [], (item: NEEmojiParseResult) => {
      if (item.text) {
        ForEach(getAitNodes(item.startIndex, item.text, this.message.message.serverExtension),
          (node: ChatAitNode) => {
            if (node.segment) {
              Span(node.text)
                .fontSize($r('app.float.chat_message_text_font_size'))
                .fontColor('#337EFF')
            } else {
              ForEach(parseTextWithLinks(node.text), (textNode: TextNode) => {
                if (textNode.type === TextNodeType.LINK && textNode.linkInfo) {
                  Span(textNode.text)
                    .fontSize($r('app.float.chat_message_text_font_size'))
                    .fontColor('#337EFF')
                    .onClick(() => {
                      this.onLinkClick(textNode.linkInfo!)
                    })
                } else {
                  Span(textNode.text)
                    .fontSize($r('app.float.chat_message_text_font_size'))
                    .fontColor($r('app.color.color_chat_title'))
                }
              })
            }
          })
      } else if (item.emoji) {
        ImageSpan($rawfile(`emoji/${item.emoji.file}`))
          .width(18)
          .height(18)
          .objectFit(ImageFit.Fill)
          .verticalAlign(ImageSpanAlignment.CENTER)
      }
    })
  }

  aboutToAppear(): void {
    if (!this.isPinCollectionMode) {
      MessageTranslationService.instance.prepareMessage(this.message)
    }
  }

  build() {
    Column() {
      // 回复消息预览（如果有）
      if (!this.message.isRevokeMsg && this.message.isReplyMsg) {
        if (this.message.replyMsg) {
          Text() {
            if (this.chatInfo) {
              Span(' | ' + parseReplyMessageUserInfo(this.message.replyMsg, this.chatInfo))
                .fontSize($r('app.float.chat_desc_text_font_size'))
                .textCase(TextCase.Normal)
                .fontColor($r('app.color.color_chat_desc'))
            }
            ForEach(sliceMessageText(parseMessageText(getReplyMessageText(this.message.replyMsg)), 30),
              (item: NEEmojiParseResult) => {
                if (item.text) {
                  Span(item.text)
                    .fontSize($r('app.float.chat_desc_text_font_size'))
                    .textCase(TextCase.Normal)
                    .fontColor($r('app.color.color_chat_desc'))
                } else if (item.emoji) {
                  ImageSpan($rawfile(`emoji/${item.emoji.file}`)).width('16')
                    .height('16')
                    .objectFit(ImageFit.Fill)
                    .verticalAlign(ImageSpanAlignment.CENTER)
                }
              })
          }
          .fontColor($r('app.color.color_chat_desc'))
          .fontSize($r('app.float.chat_desc_text_font_size'))
          .height(20)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .ellipsisMode(EllipsisMode.END)
          .margin({ bottom: 4 })
          .alignSelf(ItemAlign.Start)
          .onClick((event) => this.onReplyClick(event))
        } else {
          Text(getContext().resourceManager.getStringSync($r('app.string.chat_reply_not_exist').id))
            .fontColor($r('app.color.color_chat_desc'))
            .fontSize($r('app.float.chat_desc_text_font_size'))
            .height(20)
            .maxLines(1)
            .ellipsisMode(EllipsisMode.END)
            .margin({ bottom: 4 })
            .alignSelf(ItemAlign.Start)
        }
      }

      Column() {
        if (!this.message.isReceiveMessage() || !this.message.translatedText || this.message.translationLoading ||
          this.message.translationFailed || this.isPinCollectionMode || this.message.showOriginalText) {
        if (this.isPinCollectionMode) {
          // 列表模式保持标题、正文分开渲染，避免影响原有截断规则。
          if (this.getMultiLineTitleText().length > 0) {
            Text() {
              this.MultiLineTitleContent(this.getMultiLineTitleText())
            }
              .fontWeight(FontWeight.Bold)
              .fontSize($r('app.float.chat_message_text_font_size'))
              .fontColor($r('app.color.color_chat_title'))
              .textAlign(TextAlign.Start)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .ellipsisMode(EllipsisMode.END)
          }
          if (this.getMultiLineBodyText().length > 0) {
            Text() {
              this.MultiLineBodyContent(this.getMultiLineBodyText())
            }
            .textAlign(TextAlign.Start)
            .margin({ top: this.getMultiLineTitleText().length > 0 ? 4 : 0 })
            .maxLines(this.getMultiLineTitleText().length > 0 ? 2 : 3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .ellipsisMode(EllipsisMode.END)
          }
        } else {
          if (this.getMultiLineTitleText().length > 0) {
            Text() {
              this.MultiLineTitleContent(this.getMultiLineTitleText())
            }
            .textAlign(TextAlign.Start)
            .copyOption(CopyOptions.None)
          }
          if (this.getSelectableMultiLineText().length > 0) {
            Text() {
              this.MultiLineBodyContent(this.getMultiLineBodyText())
            }
            .textAlign(TextAlign.Start)
            .copyOption(CopyOptions.LocalDevice)
            .margin({ top: this.getMultiLineTitleText().length > 0 ? 4 : 0 })
            .selection(this.isSelectingMultiLineText() ? this.aiSearchSelectionStart : -1,
              this.isSelectingMultiLineText() ? this.aiSearchSelectionEnd : -1)
            .selectedBackgroundColor('#66337EFF')
            .bindSelectionMenu(TextSpanType.DEFAULT, this.EmptySelectionMenu, TextResponseType.DEFAULT)
            .bindSelectionMenu(TextSpanType.DEFAULT, this.EmptySelectionMenu, TextResponseType.SELECT, {
              onAppear: (start: number, end: number) => {
                if (this.mouseSelectionArea && end > start) {
                  this.handleMouseMultiLineSelection(start, end, this.mouseSelectionArea)
                }
              }
            })
            .onAreaChange((_oldArea: Area, area: Area) => {
              this.mouseSelectionArea = area
            })
            .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
              this.handleMultiLineTextSelectionChange(selectionStart, selectionEnd)
            })

          }
        }
      }

        if (!this.isPinCollectionMode && this.message.isReceiveMessage() && this.message.translationLoading) {
        Row() {
          Image($r('app.media.ic_chat_menu_translate'))
            .width(12)
            .height(12)
            .opacity(0.5)
          Text($r('app.string.chat_translation_loading'))
            .fontSize(11)
            .fontColor('#98A2B3')
            .margin({ left: 4 })
        }
        .margin({ top: 8 })
        } else if (!this.isPinCollectionMode && this.message.isReceiveMessage() && this.message.translationFailed) {
        Row() {
          Image($r('app.media.ic_chat_message_status_fail'))
            .width(12)
            .height(12)
          Text($r('app.string.chat_translation_failed_retry'))
            .fontSize(11)
            .fontColor('#F24957')
            .margin({ left: 4 })
        }
        .margin({ top: 8 })
        .onClick(() => {
          MessageTranslationService.instance.retry(this.message)
        })
        } else if (!this.isPinCollectionMode && this.message.isReceiveMessage() &&
          this.message.showTranslatedText && this.message.translatedText) {
        Column() {
          if (this.message.showOriginalText) {
            Divider()
              .strokeWidth(1)
              .color('#D6DAE0')
              .width('100%')
              .margin({ top: 8, bottom: 8 })
          }
          if (this.message.translatedTitle && this.message.translatedTitle.length > 0) {
            Text(this.message.translatedTitle)
              .fontWeight(FontWeight.Bold)
              .fontSize($r('app.float.chat_message_text_font_size'))
              .fontColor($r('app.color.color_chat_title'))
              .textAlign(TextAlign.Start)
          }
          if (this.message.translatedBody && this.message.translatedBody.length > 0) {
            Text(this.message.translatedBody)
              .fontSize($r('app.float.chat_message_text_font_size'))
              .fontColor($r('app.color.color_chat_title'))
              .textAlign(TextAlign.Start)
              .margin({ top: this.message.translatedTitle && this.message.translatedTitle.length > 0 ? 4 : 0 })
          } else if ((!this.message.translatedTitle || this.message.translatedTitle.length === 0) &&
            this.message.translatedText.length > 0) {
            Text(this.message.translatedText)
              .fontSize($r('app.float.chat_message_text_font_size'))
              .fontColor($r('app.color.color_chat_title'))
              .textAlign(TextAlign.Start)
          }
          Row() {
            Image($r('app.media.ic_chat_menu_translate'))
              .width(12)
              .height(12)
              .opacity(0.5)
            Text($r('app.string.chat_translation_tag'))
              .fontSize(11)
              .fontColor('#98A2B3')
              .margin({ left: 4 })
          }
          .margin({ top: 8 })
        }
        .alignItems(HorizontalAlign.Start)
        .gesture(LongPressGesture().onAction((event: GestureEvent) => {
          this.onMessageClick?.onTranslatedAreaLongClick?.(event, this.message)
        }))
        .onMouse((event: MouseEvent) => {
          openNestedContextAction(event, (contextEvent: MouseEvent) => {
            this.onMessageClick?.onTranslatedAreaContextMenu?.(contextEvent, this.message)
          })
        })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .alignSelf(ItemAlign.Start)
    }
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: 12,
      top: 12,
      bottom: 12,
      right: 12
    })
    .onClick((event: ClickEvent) => {
      this.onMessageClick?.onItemClick?.(event, this.message)
    })
  }
}

@ComponentV2
export struct richTextBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  @BuilderParam
  chatInfo: ChatInfo | undefined
  @Param
  aiSearchSelectingMessageId: string = ''
  @Param
  aiSearchSelectingTranslation: boolean = false
  @Param
  aiSearchSelectionStart: number = 0
  @Param
  aiSearchSelectionEnd: number = 0
  private context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext

  aboutToAppear(): void {
    // 设置当前 context 到 AppStorage，供 linkify 点击回调使用
    const context = getContext(this) as common.UIAbilityContext
    AppStorage.setOrCreate('currentUIAbilityContext', context)
  }

  private onItemClick(event: ClickEvent) {
    this.onMessageClick?.onReplyClick?.(event, this.message.replyMsg)
  }

  private onRevokeEditClick(event: ClickEvent) {
    this.onMessageClick?.onRevokeEditClick?.(event, this.message)
  }

  private getAitExtension(): string | undefined {
    return this.message.isAIResponseMsg() ? undefined : this.message.message.serverExtension
  }

  private getDisplayMessageText(): string {
    return this.message.message.text?.trimStart()?.trimEnd() ?? ''
  }

  private isSelectingMessageText(): boolean {
    const selecting = this.aiSearchSelectingMessageId.length > 0 &&
      this.aiSearchSelectingMessageId === this.message.getMessageClientId() &&
      !this.aiSearchSelectingTranslation
    debugAISearchMarkdownSelect(`richTextBuilder isSelectingMessageText msgId=${this.message.getMessageClientId()} activeId=${this.aiSearchSelectingMessageId} selecting=${selecting} translation=${this.aiSearchSelectingTranslation}`)
    return selecting
  }

  private handleMarkdownTextSelectionChange(text: string, selectionStart: number, selectionEnd: number): void {
    debugAISearchMarkdownSelect(`richTextBuilder handleMarkdownTextSelectionChange msgId=${this.message.getMessageClientId()} start=${selectionStart} end=${selectionEnd} textLength=${text.length}`)
    this.onMessageClick?.onTextSelectionChange?.(this.message, text, selectionStart, selectionEnd, false)
  }

  /**
   * 处理链接点击
   */
  private onLinkClick(linkInfo: LinkInfo) {
    LinkClickUtils.handleLinkClick(this.context, linkInfo)
  }

  build() {
    Column() {
      if (!this.message.isRevokeMsg && this.message.isReplyMsg) {
        if (this.message.replyMsg) {
          Text() {
            if (this.chatInfo) {
              Span(' | ' + parseReplyMessageUserInfo(this.message.replyMsg, this.chatInfo))
                .fontSize($r('app.float.chat_desc_text_font_size'))
                .textCase(TextCase.Normal)
                .fontColor($r('app.color.color_chat_desc'))
            }
            ForEach(sliceMessageText(parseMessageText(getReplyMessageText(this.message.replyMsg)), 30),
              (item: NEEmojiParseResult) => {
                if (item.text) {
                  Span(item.text)
                    .fontSize($r('app.float.chat_desc_text_font_size'))
                    .textCase(TextCase.Normal)
                    .fontColor($r('app.color.color_chat_desc'))
                } else if (item.emoji) {
                  ImageSpan($rawfile(`emoji/${item.emoji.file}`)).width('16')
                    .height('16')
                    .objectFit(ImageFit.Fill)
                    .verticalAlign(ImageSpanAlignment.CENTER)
                }
              })
          }
          .fontColor($r('app.color.color_chat_desc'))
          .fontSize($r('app.float.chat_desc_text_font_size'))
          .height(20)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .ellipsisMode(EllipsisMode.END)
          .margin({ bottom: 4 })
          .alignSelf(ItemAlign.Start)
          .onClick((event) => this.onItemClick(event))
        } else {
          Text(getContext().resourceManager.getStringSync($r('app.string.chat_reply_not_exist').id))
            .fontColor($r('app.color.color_chat_desc'))
            .fontSize($r('app.float.chat_desc_text_font_size'))
            .height(20)
            .maxLines(1)
            .ellipsisMode(EllipsisMode.END)
            .margin({ bottom: 4 })
            .alignSelf(ItemAlign.Start)
        }

      }
      Column() {
        if (this.message.isRevokeMsg) {
          Span(this.message.message.text)
          if (this.message.revokeEditMsg) {
            Text($r('app.string.chat_msg_undo_edit_tips'))
              .fontColor($r('app.color.color_chat_send'))
              .onClick((event) => {
                this.onRevokeEditClick(event)
              })
          }
        } else {
          ForEach(parseMessageText(this.getDisplayMessageText()), (item: NEEmojiParseResult) => {
            if (item.text) {
              ForEach(getAitNodes(item.startIndex, item.text, this.getAitExtension()),
                (node: ChatAitNode) => {
                  if (node.segment) {
                    Span(node.text)
                      .fontSize($r('app.float.chat_message_text_font_size'))
                      .textCase(TextCase.Normal)
                      .fontColor('#337EFF')
                  } else {
                    AIMarkdownText({
                      content: node.text,
                      selecting: this.isSelectingMessageText(),
                      onSelectionChange: (text: string, selectionStart: number, selectionEnd: number) => {
                        this.handleMarkdownTextSelectionChange(text, selectionStart, selectionEnd)
                      }
                    })

                  }
                })

            } else if (item.emoji) {
              ImageSpan($rawfile(`emoji/${item.emoji.file}`))
                .width(18)
                .height(18)
                .objectFit(ImageFit.Fill)
                .verticalAlign(ImageSpanAlignment.CENTER)
            }
          })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .alignSelf(ItemAlign.Start)
    }.alignItems(HorizontalAlign.Start)
    .padding({
      left: 12,
      top: 12,
      bottom: 12,
      right: 12
    })
  }
}


@ComponentV2
export struct textBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  @BuilderParam
  chatInfo: ChatInfo | undefined
  @Param
  aiSearchSelectingMessageId: string = ''
  @Param
  aiSearchSelectingTranslation: boolean = false
  @Param
  aiSearchSelectionStart: number = 0
  @Param
  aiSearchSelectionEnd: number = 0
  private mouseMessageArea: Area | undefined = undefined
  private mouseTranslationArea: Area | undefined = undefined
  private context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext

  private onItemClick(event: ClickEvent) {
    this.onMessageClick?.onReplyClick?.(event, this.message.replyMsg)
  }

  private onRevokeEditClick(event: ClickEvent) {
    this.onMessageClick?.onRevokeEditClick?.(event, this.message)
  }

  private getAitExtension(): string | undefined {
    return this.message.isAIResponseMsg() ? undefined : this.message.message.serverExtension
  }

  private getDisplayMessageText(): string {
    const text = this.message.message.text ?? ''
    if (this.message.message.aiConfig?.aiStatus === V2NIMMessageAIStatus.V2NIM_MESSAGE_AI_STATUS_AT) {
      return buildAitDisplayText(text, this.getAitExtension())
    }
    return text
  }

  private getSelectableMessageText(): string {
    return this.getDisplayMessageText().trimStart().trimEnd()
  }

  private getSelectableMessageTextLength(): number {
    const text = this.getSelectableMessageText()
    return getRenderedTextLength(text, getEmojiRenderUnits(text))
  }

  private getSelectableTranslatedText(): string {
    return this.message.translatedText ?? ''
  }

  private isSelectingMessageText(): boolean {
    return this.aiSearchSelectingMessageId.length > 0 &&
      this.aiSearchSelectingMessageId === this.message.getMessageClientId() &&
      !this.aiSearchSelectingTranslation
  }

  private isSelectingTranslationText(): boolean {
    return this.aiSearchSelectingMessageId.length > 0 &&
      this.aiSearchSelectingMessageId === this.message.getMessageClientId() &&
      this.aiSearchSelectingTranslation
  }

  /**
   * 处理链接点击
   */
  private onLinkClick(linkInfo: LinkInfo) {
    LinkClickUtils.handleLinkClick(this.context, linkInfo)
  }

  private handleMessageTextSelectionChange(selectionStart: number, selectionEnd: number): void {
    const text = this.getSelectableMessageText()
    const range = normalizeRenderedSelectionRange(text, getEmojiRenderUnits(text), selectionStart, selectionEnd)
    this.onMessageClick?.onTextSelectionChange?.(this.message, text, range[0], range[1], false)
  }

  private handleMouseMessageSelection(start: number, end: number, area: Area): void {
    const text = this.getSelectableMessageText()
    const range = normalizeRenderedSelectionRange(text, getEmojiRenderUnits(text), start, end)
    this.onMessageClick?.onMouseTextSelection?.(this.message, text, range[0], range[1], false, area, start, end)
  }

  private handleTranslationTextSelectionChange(selectionStart: number, selectionEnd: number): void {
    this.onMessageClick?.onTextSelectionChange?.(this.message, this.getSelectableTranslatedText(),
      selectionStart, selectionEnd, true)
  }

  @Builder
  private EmptySelectionMenu() {
    Blank()
      .width(1)
      .height(1)
      .opacity(0)
  }

  aboutToAppear(): void {
    MessageTranslationService.instance.prepareMessage(this.message)
  }

  build() {
    Column() {
      if (!this.message.isRevokeMsg && this.message.isReplyMsg) {
        if (this.message.replyMsg) {
          Text() {
            if (this.chatInfo) {
              Span(' | ' + parseReplyMessageUserInfo(this.message.replyMsg, this.chatInfo))
                .fontSize($r('app.float.chat_desc_text_font_size'))
                .textCase(TextCase.Normal)
                .fontColor($r('app.color.color_chat_desc'))
            }
            ForEach(sliceMessageText(parseMessageText(getReplyMessageText(this.message.replyMsg)), 30),
              (item: NEEmojiParseResult) => {
                if (item.text) {
                  Span(item.text)
                    .fontSize($r('app.float.chat_desc_text_font_size'))
                    .textCase(TextCase.Normal)
                    .fontColor($r('app.color.color_chat_desc'))
                } else if (item.emoji) {
                  ImageSpan($rawfile(`emoji/${item.emoji.file}`)).width('16')
                    .height('16')
                    .objectFit(ImageFit.Fill)
                    .verticalAlign(ImageSpanAlignment.CENTER)
                }
              })
          }
          .fontColor($r('app.color.color_chat_desc'))
          .fontSize($r('app.float.chat_desc_text_font_size'))
          .height(20)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .ellipsisMode(EllipsisMode.END)
          .margin({ bottom: 4 })
          .alignSelf(ItemAlign.Start)
          .onClick((event) => this.onItemClick(event))
        } else {
          Text(getContext().resourceManager.getStringSync($r('app.string.chat_reply_not_exist').id))
            .fontColor($r('app.color.color_chat_desc'))
            .fontSize($r('app.float.chat_desc_text_font_size'))
            .height(20)
            .maxLines(1)
            .ellipsisMode(EllipsisMode.END)
            .margin({ bottom: 4 })
            .alignSelf(ItemAlign.Start)
        }

      }
      Column() {
        if (!this.message.isReceiveMessage() || !this.message.translatedText || this.message.translationLoading ||
          this.message.translationFailed || this.message.showOriginalText) {
        Text() {
          if (this.message.isRevokeMsg) {
            Span(this.message.message.text)
            if (this.message.revokeEditMsg) {
              Span($r('app.string.chat_msg_undo_edit_tips'))
                .fontColor($r('app.color.color_chat_send'))
                .onClick((event) => {
                  this.onRevokeEditClick(event)
                })
            }
          } else {
            ForEach(parseMessageText(this.getSelectableMessageText()), (item: NEEmojiParseResult) => {
              if (item.text) {
                ForEach(getAitNodes(item.startIndex, item.text, this.getAitExtension()),
                  (node: ChatAitNode) => {
                    if (node.segment) {
                      Span(node.text)
                        .fontSize($r('app.float.chat_message_text_font_size'))
                        .textCase(TextCase.Normal)
                        .fontColor('#337EFF')
                    } else {
                      ForEach(parseTextWithLinks(node.text), (textNode: TextNode) => {
                        if (textNode.type === TextNodeType.LINK && textNode.linkInfo) {
                          Span(textNode.text)
                            .fontSize($r('app.float.chat_message_text_font_size'))
                            .textCase(TextCase.Normal)
                            .fontColor('#337EFF')
                            .onClick(() => {
                              this.onLinkClick(textNode.linkInfo!)
                            })
                        } else {
                          Span(textNode.text)
                            .fontSize($r('app.float.chat_message_text_font_size'))
                            .textCase(TextCase.Normal)
                            .fontColor($r('app.color.color_chat_title'))
                        }
                      })
                    }
                  })

              } else if (item.emoji) {
                ImageSpan($rawfile(`emoji/${item.emoji.file}`))
                  .width(18)
                  .height(18)
                  .objectFit(ImageFit.Fill)
                  .verticalAlign(ImageSpanAlignment.CENTER)
              }
            })
          }
        }
        .lineHeight(20)
        .fontSize($r('app.float.chat_subtitle_text_font_size'))
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .ellipsisMode(EllipsisMode.END)
        .copyOption(CopyOptions.LocalDevice)
        .selection(this.isSelectingMessageText() ? this.aiSearchSelectionStart : -1,
          this.isSelectingMessageText() ? this.aiSearchSelectionEnd : -1)
        .selectedBackgroundColor('#66337EFF')
        .bindSelectionMenu(TextSpanType.DEFAULT, this.EmptySelectionMenu, TextResponseType.DEFAULT)
        .bindSelectionMenu(TextSpanType.DEFAULT, this.EmptySelectionMenu, TextResponseType.SELECT, {
          onAppear: (start: number, end: number) => {
            if (this.mouseMessageArea && end > start) {
              this.handleMouseMessageSelection(start, end, this.mouseMessageArea)
            }
          }
        })
        .onAreaChange((_oldArea: Area, area: Area) => {
          this.mouseMessageArea = area
        })
        .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
          this.handleMessageTextSelectionChange(selectionStart, selectionEnd)
        })

      }

        if (this.message.isReceiveMessage() && this.message.translationLoading) {
        Row() {
          Image($r('app.media.ic_chat_menu_translate'))
            .width(12)
            .height(12)
            .opacity(0.5)
          Text($r('app.string.chat_translation_loading'))
            .fontSize(11)
            .fontColor('#98A2B3')
            .margin({ left: 4 })
        }
        .margin({ top: 8 })
        } else if (this.message.isReceiveMessage() && this.message.translationFailed) {
        Row() {
          Image($r('app.media.ic_chat_message_status_fail'))
            .width(12)
            .height(12)
          Text($r('app.string.chat_translation_failed_retry'))
            .fontSize(11)
            .fontColor('#F24957')
            .margin({ left: 4 })
        }
        .margin({ top: 8 })
        .onClick(() => {
          MessageTranslationService.instance.retry(this.message)
        })
        } else if (this.message.isReceiveMessage() && this.message.showTranslatedText && this.message.translatedText) {
        Column() {
          if (this.message.showOriginalText) {
            Divider()
              .strokeWidth(1)
              .color('#D6DAE0')
              .width('100%')
              .margin({ top: 8, bottom: 8 })
          }
          Text(this.message.translatedText ?? '')
            .lineHeight(20)
            .fontSize($r('app.float.chat_subtitle_text_font_size'))
            .fontColor($r('app.color.color_chat_title'))
            .textAlign(TextAlign.Start)
            .copyOption(CopyOptions.LocalDevice)
            .selection(this.isSelectingTranslationText() ? this.aiSearchSelectionStart : -1,
              this.isSelectingTranslationText() ? this.aiSearchSelectionEnd : -1)
            .selectedBackgroundColor('#66337EFF')
            .bindSelectionMenu(TextSpanType.DEFAULT, this.EmptySelectionMenu, TextResponseType.DEFAULT)
            .bindSelectionMenu(TextSpanType.DEFAULT, this.EmptySelectionMenu, TextResponseType.SELECT, {
              onAppear: (start: number, end: number) => {
                if (this.mouseTranslationArea && end > start) {
                  this.onMessageClick?.onMouseTextSelection?.(this.message, this.getSelectableTranslatedText(),
                    start, end, true, this.mouseTranslationArea, start, end)
                }
              }
            })
            .onAreaChange((_oldArea: Area, area: Area) => {
              this.mouseTranslationArea = area
            })
            .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
              this.handleTranslationTextSelectionChange(selectionStart, selectionEnd)
            })

          Row() {
            Image($r('app.media.ic_chat_menu_translate'))
              .width(12)
              .height(12)
              .opacity(0.5)
            Text($r('app.string.chat_translation_tag'))
              .fontSize(11)
              .fontColor('#98A2B3')
              .margin({ left: 4 })
          }
          .margin({ top: 8 })
        }
        .alignItems(HorizontalAlign.Start)
        .gesture(LongPressGesture().onAction((event: GestureEvent) => {
          this.onMessageClick?.onTranslatedAreaLongClick?.(event, this.message)
        }))
        .onMouse((event: MouseEvent) => {
          openNestedContextAction(event, (contextEvent: MouseEvent) => {
            this.onMessageClick?.onTranslatedAreaContextMenu?.(contextEvent, this.message)
          })
        })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .alignSelf(ItemAlign.Start)
    }.alignItems(HorizontalAlign.Start)
    .padding({
      left: 12,
      top: 12,
      bottom: 12,
      right: 12
    })
  }
}


@ComponentV2
export struct pinTextBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  private context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext

  /**
   * 处理链接点击
   */
  private onLinkClick(linkInfo: LinkInfo) {
    LinkClickUtils.handleLinkClick(this.context, linkInfo)
  }

  build() {
    Column() {
      Text() {
        ForEach(parseMessageText(this.message.message.text?.trimStart()?.trimEnd()), (item: NEEmojiParseResult) => {
          if (item.text) {
            ForEach(parseTextWithLinks(item.text), (textNode: TextNode) => {
              if (textNode.type === TextNodeType.LINK && textNode.linkInfo) {
                Span(textNode.text)
                  .fontSize($r('app.float.chat_message_text_font_size'))
                  .textCase(TextCase.Normal)
                  .fontColor('#337EFF')
                  .onClick(() => {
                    this.onLinkClick(textNode.linkInfo!)
                  })
              } else {
                Span(textNode.text)
                  .fontSize($r('app.float.chat_message_text_font_size'))
                  .textCase(TextCase.Normal)
                  .fontColor($r('app.color.color_chat_title'))
              }
            })
          } else if (item.emoji) {
            ImageSpan($rawfile(`emoji/${item.emoji.file}`)).width('18')
              .height('18')
              .objectFit(ImageFit.Fill)
              .verticalAlign(ImageSpanAlignment.CENTER)
          }
        })
      }
      .fontColor($r('app.color.color_chat_title'))
      .lineHeight(20)
      .fontSize($r('app.float.chat_subtitle_text_font_size'))
      .maxLines(3)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .ellipsisMode(EllipsisMode.END)
    }
  }
}


@ComponentV2
export struct historyTextBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  private context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext

  /**
   * 处理链接点击
   */
  private onLinkClick(linkInfo: LinkInfo) {
    LinkClickUtils.handleLinkClick(this.context, linkInfo)
  }

  build() {
    Column() {
      Text() {
        ForEach(parseMessageText(this.message.message.text?.trimStart()?.trimEnd()), (item: NEEmojiParseResult) => {
          if (item.text) {
            ForEach(parseTextWithLinks(item.text), (textNode: TextNode) => {
              if (textNode.type === TextNodeType.LINK && textNode.linkInfo) {
                Span(textNode.text)
                  .fontSize($r('app.float.chat_message_text_font_size'))
                  .textCase(TextCase.Normal)
                  .fontColor('#337EFF')
                  .onClick(() => {
                    this.onLinkClick(textNode.linkInfo!)
                  })
              } else {
                Span(textNode.text)
                  .fontSize($r('app.float.chat_message_text_font_size'))
                  .textCase(TextCase.Normal)
                  .fontColor($r('app.color.color_chat_title'))
              }
            })
          } else if (item.emoji) {
            ImageSpan($rawfile(`emoji/${item.emoji.file}`)).width('18')
              .height('18')
              .objectFit(ImageFit.Fill)
              .verticalAlign(ImageSpanAlignment.CENTER)
          }
        })
      }
      .fontColor($r('app.color.color_chat_title'))
      .lineHeight(20)
      .fontSize($r('app.float.chat_subtitle_text_font_size'))
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .ellipsisMode(EllipsisMode.END)
      .padding({
        left: 14,
        right: 14,
        top: 10,
        bottom: 10
      })
      // .margin({ top: 6 })
    }
  }
}

@ComponentV2
export struct imageBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  @Local thumbUrl?: string
  @Local url?: string
  // 本地原图作为缩略图时按 EXIF 转正后的像素与比例，保证与大图同一套方向标准
  @Local rotatedThumb?: image.PixelMap
  @Local rotatedThumbRatio: number = 0
  // CDN 缩略图不可用（如超大图被拒）时，下载原图后本地缩小得到的缩略像素
  @Local fallbackThumb?: image.PixelMap
  private fallbackThumbLoading: boolean = false
  // 实际加载到的画面比例：缩略图框跟随它，避免与详情页取景不一致（被 Cover 裁掉）
  @Local loadedRatio: number = 0

  build() {
    Column() {
      Image(this.rotatedThumb ?? this.fallbackThumb ?? (this.thumbUrl ?? this.url))
        .objectFit(ImageFit.Cover)
        .width(getImageWidth(this.message))
        .height(this.getDisplayRatio() > 0 ? getImageWidth(this.message) / this.getDisplayRatio() :
        getImageHeight(this.message))
        .borderRadius(8)
        .gesture(LongPressGesture().onAction((event: GestureEvent) => {
          this.onMessageClick?.onItemLongClick?.(event, this.message)
        }), GestureMask.IgnoreInternal)
        .onMouse((event: MouseEvent) => {
          openNestedContextAction(event, (contextEvent: MouseEvent) => {
            this.onMessageClick?.onItemContextMenu?.(contextEvent, this.message)
          })
        })
        .onComplete((data) => {
          // 用实际画面比例校正气泡框，保证缩略图与详情页取景一致（方向 + 不裁切）
          if (data && data.width > 0 && data.height > 0) {
            this.loadedRatio = data.width / data.height
          }
          // 图片加载完成后，缓存 PixelMap（用于预览时作为占位图）
          this.cacheThumbPixelMap()
        })
        .onError(() => {
          // CDN 缩略图不可用时（超大图会被 CDN 拒绝：FileTooBig）下载原图本地缩小，避免气泡空白
          this.loadFallbackThumb()
        })
    }
  }

  /**
   * CDN 缩略图拿不到时（例如原图过大，CDN 直接返回 400 FileTooBig），
   * 下载原图并在本地按缩略尺寸解码，避免图片消息渲染成空白。
   */
  private loadFallbackThumb(): void {
    if (this.fallbackThumbLoading || this.fallbackThumb !== undefined || this.rotatedThumb !== undefined) {
      return
    }
    const remoteUrl: string = this.message.getImageUrl()
    if (!remoteUrl.startsWith('http')) {
      return
    }
    this.fallbackThumbLoading = true
    const httpRequest = http.createHttp()
    httpRequest.request(remoteUrl, {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      connectTimeout: 20000,
      readTimeout: 60000
    }).then((response) => {
      if (response.responseCode !== 200 || !(response.result instanceof ArrayBuffer)) {
        Logger.warn('ChatKitUI', 'netease image fallback download failed, code:',
          response.responseCode, this.message.getMessageClientId())
        return
      }
      const imageSource = image.createImageSource(response.result as ArrayBuffer)
      decodeThumbPixelMap(imageSource).then((pixelMap) => {
        this.fallbackThumb = pixelMap
        // 同步给预览页做占位：预览默认拿服务端缩略图占位，超大图 CDN 会 400 导致打开就是空白
        this.message.cachedThumbPixelMap = pixelMap
        Logger.info('ChatKitUI', 'netease image fallback thumb ready:',
          this.message.getMessageClientId())
      }).catch((err: Error) => {
        Logger.warn('ChatKitUI', 'netease image fallback decode failed:', err.message)
      }).finally(() => {
        imageSource.release()
      })
    }).catch((err: Error) => {
      Logger.warn('ChatKitUI', 'netease image fallback request failed:', err.message)
    }).finally(() => {
      httpRequest.destroy()
      this.fallbackThumbLoading = false
    })
  }

  // 优先用实际加载到的比例；本地转正图在加载完成前用转正后的比例兜底
  private getDisplayRatio(): number {
    return this.loadedRatio > 0 ? this.loadedRatio : this.rotatedThumbRatio
  }

  aboutToAppear(): void {
    this.url = this.message.getImageUrl()
    this.message.getImageThumbUrl().then((thumbUrl) => {
      this.thumbUrl = thumbUrl
      this.prepareLocalThumb(thumbUrl)
    })
  }

  /**
   * 本地原图直接当缩略图时，解码器不会应用 EXIF，会出现"缩略图不转、大图转"的割裂，
   * 这里和大图预览用同一套方向标准（ImageExifUtils）。
   * 服务端缩略图本身已按 EXIF 生成，不需要再处理。
   */
  private async prepareLocalThumb(thumbUrl: string): Promise<void> {
    if (!thumbUrl.startsWith('file://')) {
      return
    }
    try {
      // file:// 的 authority 是 bundleName，必须用 FileUri 解析，不能直接截字符串
      const path: string = new fileUri.FileUri(thumbUrl).path
      const angle: number = await resolveImageRotationFromFile(path)
      if (angle === 0) {
        return
      }
      const imageSource = image.createImageSource(path)
      try {
        const pixelMap = await decodeThumbPixelMap(imageSource)
        await pixelMap.rotate(angle)
        const info = await pixelMap.getImageInfo()
        this.rotatedThumbRatio = info.size.width / info.size.height
        this.rotatedThumb = pixelMap
        // 预览打开时用它做占位图，占位图方向也要一致
        this.message.cachedThumbPixelMap = pixelMap
      } finally {
        imageSource.release()
      }
    } catch (err) {
      Logger.warn('ChatKitUI', 'prepareLocalThumb failed, keep original thumbnail |', thumbUrl, err)
    }
  }

  /**
   * 缓存缩略图的 PixelMap
   * 用于在图片预览时，网络不可用的情况下作为占位图显示，避免黑屏
   */
  private cacheThumbPixelMap(): void {
    // 已经按 EXIF 转正过（或已缓存），不要再用未转正的像素覆盖
    if (this.message.cachedThumbPixelMap || this.rotatedThumb !== undefined) {
      return
    }

    const imageUrl = this.thumbUrl ?? this.url
    if (!imageUrl) {
      return
    }

    // 本地文件路径直接使用 createImageSource
    if (imageUrl.startsWith('file://') || imageUrl.startsWith('/')) {
      try {
        const filePath = imageUrl.startsWith('file://') ? imageUrl.replace('file://', '') : imageUrl
        const imageSource = image.createImageSource(filePath)
        decodeThumbPixelMap(imageSource).then((pixelMap) => {
          this.message.cachedThumbPixelMap = pixelMap
        }).catch((err: Error) => {
          Logger.debug('ChatKitUI', 'netease cacheThumbPixelMap createPixelMap failed:', err.message)
        }).finally(() => {
          // 解码器用完必须释放，成功路径同样会泄漏
          imageSource.release()
        })
      } catch (err) {
        Logger.debug('ChatKitUI', 'netease cacheThumbPixelMap failed:', err)
      }
    } else if (imageUrl.startsWith('http://') || imageUrl.startsWith('https://')) {
      // 网络图片需要先下载再创建 PixelMap
      import('@ohos.net.http')
        .then((httpModule) => {
        const httpRequest = http.createHttp()
        httpRequest.request(imageUrl, {
          method: http.RequestMethod.GET,
          expectDataType: http.HttpDataType.ARRAY_BUFFER
        }).then((response) => {
          if (response.responseCode === 200 && response.result instanceof ArrayBuffer) {
            const imageSource = image.createImageSource(response.result)
            decodeThumbPixelMap(imageSource).then((pixelMap) => {
              this.message.cachedThumbPixelMap = pixelMap
            }).catch((err: Error) => {
              Logger.debug('ChatKitUI', 'netease cacheThumbPixelMap createPixelMap from http failed:', err.message)
            }).finally(() => {
              imageSource.release()
            })
          }
        }).catch((err: Error) => {
          Logger.debug('ChatKitUI', 'netease cacheThumbPixelMap http request failed:', err.message)
        }).finally(() => {
          httpRequest.destroy()
        })
      })
    }
  }
}

@ComponentV2
export struct videoBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  @Local videoMessageThumbnail?: image.PixelMap

  showLoading() {
    if ((this.message.message.attachment as V2NIMMessageFileAttachment).path === undefined) {
      if (this.message.downloadProgress > 0) {
        return true
      }
    }
    return false
  }

  async aboutToAppear(): Promise<void> {
    this.videoMessageThumbnail = await getVideoMessageThumbnail(this.message)
  }

  build() {
    Stack() {
      Image(this.videoMessageThumbnail ?? getVideoMessageUrl(this.message)).objectFit(ImageFit.Auto)
        .width(getImageWidth(this.message)).height(getImageHeight(this.message))
        .borderRadius(8)
      Image($r('app.media.ic_chat_message_video')).objectFit(ImageFit.Auto)
        .width(60).height(60)
        .visibility(!this.showLoading() ? Visibility.Visible : Visibility.Hidden)

      Row() {
        Column()
          .width(3)
          .height(18)
          .backgroundColor(Color.White)
          .borderRadius(3)
        Column()
          .width(3)
          .height(18)
          .backgroundColor(Color.White)
          .borderRadius(3)
          .margin({
            left: 6
          })
      }
      .width(12)
      .height(18)
      .backgroundColor(Color.Transparent)
      .visibility(this.showLoading() ? Visibility.Visible : Visibility.Hidden)

      Progress({ value: 0, total: 100, type: ProgressType.Ring })
        .width(42)
        .height(42)
        .value(this.message.downloadProgress)
        .color(Color.White)// 进度条前景色为灰色
        .style({ strokeWidth: 3 })// 设置strokeWidth进度条宽度为15.0vp
        .visibility(this.showLoading() ? Visibility.Visible : Visibility.Hidden)

      // 视频时长显示
      Text(formatVideoDuration(getVideoDuration(this.message)))
        .fontSize(12)
        .fontColor(Color.White)
        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .backgroundColor('rgba(0, 0, 0, 0.5)')
        .borderRadius(4)
        .position({ right: 6, bottom: 6 })
        .visibility(getVideoDuration(this.message) > 0 ? Visibility.Visible : Visibility.Hidden)
    }.gesture(LongPressGesture().onAction((event: GestureEvent) => {
      this.onMessageClick?.onItemLongClick?.(event, this.message)
    }), GestureMask.IgnoreInternal)
      .onMouse((event: MouseEvent) => {
        openNestedContextAction(event, (contextEvent: MouseEvent) => {
          this.onMessageClick?.onItemContextMenu?.(contextEvent, this.message)
        })
      })
  }
}

@ComponentV2
export struct callBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined

  build() {
    Row() {
      if (this.message.isReceiveMsg) {
        Image(getCallMessageIcon(this.message)).width(24).height(24).align(Alignment.Start)
        Text(getCallMessageText(this.message)).lineHeight(20).margin({ left: 6 })
      } else {
        Text(getCallMessageText(this.message)).lineHeight(20)
          .fontSize($r('app.float.chat_subtitle_text_font_size'))
          .fontColor($r('app.color.color_chat_title'))
        Image(getCallMessageIcon(this.message)).width(24).height(24).align(Alignment.Start).margin({ left: 6 })
      }
    }
    .padding({
      left: 12,
      top: 12,
      bottom: 12,
      right: 12
    })
    .onClick(() => {
      if (this.message.getConversationType() !== V2NIMConversationType.V2NIM_CONVERSATION_TYPE_P2P) {
        // only p2p, ignore
        return
      }
      if (this.message.getMessageType() !== V2NIMMessageType.V2NIM_MESSAGE_TYPE_CALL) {
        // only call message, ignore
        return
      }

      // 创建呼叫参数（核心：动态传入选中的callType）
      const targetId: string = ChatKitClient.nim.conversationIdUtil.parseConversationTargetId(this.message.getConversationId())

      // 检查是否开启仅好友通话限制
      if (IMKitConfigCenter.enableOnlyFriendCall && !NEFriendUserCache.getInstance().hasFriendRelation(targetId)) {
        NECommonUtils.showToast($r('app.string.chat_not_friend_call_tip'))
        return
      }

      // call
      const callAttachment = this.message.message.attachment as V2NIMMessageCallAttachment | undefined
      let callType: number = 1; // 默认音频通话
      if (callAttachment?.type === 2) { // is video?
        callType = 2;
      }
      ChatKitUIClient.getInstance().call(targetId, callType)
    })
  }
}


@ComponentV2
export struct fileBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined

  build() {
    Row() {
      Stack({}) {
        Image(getFileMessageIcon(this.message))
          .objectFit(ImageFit.Auto)
          .width(35)
          .height(35)
          .margin({ left: 12, top: 12, bottom: 12 })
        Column()
          .width(35)
          .height(35)
          .margin({ left: 12, top: 12, bottom: 12 })
          .backgroundColor($r('app.color.color_chat_converse_bg'))
          .opacity(0.8)
          .borderRadius(6)
          .visibility(this.message.downloadProgress >= 0 ? Visibility.Visible : Visibility.Hidden)
        Progress({ value: 0, total: 100, type: ProgressType.Ring })
          .width(20)
          .height(20)
          .value(this.message.downloadProgress)
          .margin({ left: 16, top: 16, bottom: 12 })
          .color(Color.White)// 进度条前景色为灰色
          .style({ strokeWidth: 3 })// 设置strokeWidth进度条宽度为15.0vp
          .visibility(this.message.downloadProgress >= 0 ? Visibility.Visible : Visibility.Hidden)
      }

      Column() {
        Text(getFileMessageName(this.message))
          .fontColor($r('app.color.color_chat_title'))
          .fontSize($r('app.float.chat_desc_text_font_size'))
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Start)
          .width('100%')
          .height(20)
          .maxLines(1)
          .ellipsisMode(EllipsisMode.CENTER)
        Text(getFileMessageSize(this.message))
          .fontColor('#666666')
          .fontSize(10)
          .width('100%')
          .textAlign(TextAlign.Start)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .maxLines(1)
          .margin({ top: 2 })
      }.padding({ left: 12, right: 12 }).width('70%').align(Alignment.Start)
    }
  }
}

@ComponentV2
export struct locationBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  @Local imagePex: image.PixelMap | undefined

  aboutToAppear(): void {
    if (this.message) {

      let attachment = this.message.message.attachment as V2NIMMessageLocationAttachment;
      let staticMapMarker: staticMap.StaticMapMarker = {
        location: {
          latitude: attachment.latitude,
          longitude: attachment.longitude
        },
        defaultIconSize: staticMap.IconSize.SMALL
      };
      let staticMapOptions: staticMap.StaticMapOptions = {
        location: {
          latitude: attachment.latitude,
          longitude: attachment.longitude
        },
        zoom: 15,
        imageWidth: 300,
        imageHeight: 100,
        markers: [staticMapMarker],
      };

      // 获取静态图
      staticMap.getMapImage(staticMapOptions).then((value) => {
        this.imagePex = value;
        Logger.info('ChatKitUI', "netease location Succeeded in getting image.");
      }).catch((error: BusinessError) => {
        Logger.info('ChatKitUI', "netease location fail in getting image.", error.code, error.message);
      });
    }
  }

  build() {
    Column() {
      Text(this.message?.message.text)
        .fontColor($r('app.color.color_chat_title'))
        .fontSize($r('app.float.chat_title_text_font_size'))
        .textAlign(TextAlign.Start)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 12, top: 12, right: 12 })
      Text((this.message?.message.attachment as V2NIMMessageLocationAttachment).address)
        .fontColor($r('app.color.color_chat_desc'))
        .fontSize($r('app.float.chat_desc_text_font_size'))
        .textAlign(TextAlign.Start)
        .maxLines(1)
        .margin({ top: 6 })
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 12, right: 12 })
      if (this.imagePex) {
        Image(this.imagePex)
          .width('100%')
          .height(88)
          .margin({ top: 8 })
          .draggable(false)
      } else {
        Image($r('app.media.ic_chat_location_default'))
          .width('100%')
          .height(88)
          .margin({ top: 8 })
          .draggable(false)
      }
    }.alignItems(HorizontalAlign.Start)
  }
}


@ComponentV2
export struct pinLocationBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  @Local imagePex: image.PixelMap | undefined

  aboutToAppear(): void {
    if (this.message) {

      let attachment = this.message.message.attachment as V2NIMMessageLocationAttachment;
      let staticMapMarker: staticMap.StaticMapMarker = {
        location: {
          latitude: attachment.latitude,
          longitude: attachment.longitude
        },
        defaultIconSize: staticMap.IconSize.SMALL
      };
      let staticMapOptions: staticMap.StaticMapOptions = {
        location: {
          latitude: attachment.latitude,
          longitude: attachment.longitude
        },
        zoom: 15,
        imageWidth: 300,
        imageHeight: 100,
        markers: [staticMapMarker],
      };

      // 获取静态图
      staticMap.getMapImage(staticMapOptions).then((value) => {
        this.imagePex = value;
        Logger.info('ChatKitUI', "netease location Succeeded in getting image.");
      }).catch((error: BusinessError) => {
        Logger.info('ChatKitUI', "netease location fail in getting image.", error.code, error.message);
      });
    }
  }

  build() {
    Column() {
      Text(this.message?.message.text)
        .fontColor($r('app.color.color_chat_title'))
        .fontSize($r('app.float.chat_title_text_font_size'))
        .textAlign(TextAlign.Start)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 12, top: 12, right: 12 })
      Text((this.message?.message.attachment as V2NIMMessageLocationAttachment).address)
        .fontColor($r('app.color.color_chat_desc'))
        .fontSize($r('app.float.chat_desc_text_font_size'))
        .textAlign(TextAlign.Start)
        .maxLines(1)
        .margin({ top: 6 })
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ left: 12, right: 12 })
      if (this.imagePex) {
        Image(this.imagePex)
          .width('100%')
          .height(88)
          .margin({ top: 8 })
          .draggable(false)
      } else {
        Image($r('app.media.ic_chat_location_default'))
          .width('100%')
          .height(88)
          .margin({ top: 8 })
          .draggable(false)
      }
    }.alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct unknownBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined

  build() {
    Column() {
      Text($r('app.string.chat_msg_unknown_type'))
        .fontColor($r('app.color.color_chat_title'))
        .lineHeight(20)
        .fontSize($r('app.float.chat_subtitle_text_font_size'))
    }
    .padding({
      left: 12,
      top: 12,
      bottom: 12,
      right: 12
    })
  }
}

@ComponentV2
export struct mergedMessageBuilder {
  @BuilderParam
  message: NIMMessageInfo
  @BuilderParam
  onMessageClick: MessageItemClick | undefined
  mergedAttachment: MergedMessageAttachment | undefined
  private context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext

  aboutToAppear(): void {
    if (this.message) {
      this.mergedAttachment = this.message.customAttachment as MergedMessageAttachment
    }
  }

  /**
   * 处理链接点击
   */
  private onLinkClick(linkInfo: LinkInfo) {
    LinkClickUtils.handleLinkClick(this.context, linkInfo)
  }

  build() {
    Column() {
      if (this.mergedAttachment) {
        Text($r('app.string.chat_merged_message_title', this.mergedAttachment.sessionName))
          .fontColor($r('app.color.color_chat_title'))
          .fontSize($r('app.float.chat_title_text_font_size'))
          .height(18)
          .margin({ top: 6, bottom: 4 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .ellipsisMode(EllipsisMode.CENTER)
        Text() {
          ForEach(parseText(this.message.mergedContent), (item: NEEmojiParseResult) => {
            if (item.text) {
              // 解析文本中的链接
              ForEach(parseTextWithLinks(item.text), (textNode: TextNode) => {
                if (textNode.type === TextNodeType.LINK && textNode.linkInfo) {
                  // 链接文本 - 蓝色可点击
                  Span(textNode.text)
                    .fontSize($r('app.float.chat_message_text_font_size'))
                    .textCase(TextCase.Normal)
                    .fontColor('#337EFF')
                    .onClick(() => {
                      this.onLinkClick(textNode.linkInfo!)
                    })
                } else {
                  // 普通文本
                  Span(textNode.text)
                    .fontSize($r('app.float.chat_message_text_font_size'))
                    .textCase(TextCase.Normal)
                    .fontColor($r('app.color.color_chat_desc'))
                }
              })
            } else if (item.emoji) {
              ImageSpan($rawfile(`emoji/${item.emoji.file}`)).width('18')
                .height('18')
                .objectFit(ImageFit.Fill)
                .verticalAlign(ImageSpanAlignment.CENTER)
            }
          })
        }
        .fontSize($r('app.float.chat_subtitle_text_font_size'))
        .maxLines(3)
        .lineHeight(20)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .ellipsisMode(EllipsisMode.END)
        .margin({ bottom: 6 })

        Line().width('100%').height(1).backgroundColor($r('app.color.color_chat_divider_line'))
        Text($r('app.string.chat_merged_message_desc'))
          .fontColor($r('app.color.color_chat_desc'))
          .fontSize($r('app.float.chat_subtitle_text_font_size'))
          .height(18).margin({ top: 6, bottom: 6 })
      }
    }
    .margin({
      left: 4,
      top: 4,
      bottom: 4,
      right: 4
    })
    .padding({ left: 12, right: 6 })
    .backgroundColor($r('app.color.color_chat_page_bg'))
    .borderRadius(12)
    .alignItems(HorizontalAlign.Start)
  }
}
