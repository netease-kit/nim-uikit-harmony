/*
 * Copyright (c) 2022 NetEase, Inc. All rights reserved.
 * Use of this source code is governed by a MIT license that can be
 * found in the LICENSE file.
 *
 */

import { Logger , RouteNames , FeatureFlags } from '@nimkit/common';
import {
  ContactRepo,
  DisposableBag,
  FriendEventRepo,
  IMKitConfigCenter,
  LoginEventRepo,
  NEUserWithFriend,
  TeamEventRepo
} from '@nimkit/chatkit';
import { ContactFlatRow, ContactRowDataSource } from '../model/ContactRowDataSource'
import {
  AvatarColorUntil,
  AvatarItem,
  CommonEmptyResult,
  ListGroupHeader,
  NavigationTitleBuilder,
  NECommonUtils,
  ViewItem,
  ViewItemBuilder
} from '@nimkit/common';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import {
  V2NIMDataSyncState,
  V2NIMDataSyncType,
  V2NIMError,
  V2NIMFriendAddApplication,
  V2NIMTeamJoinActionInfo
} from '@nimsdk/base';
import { NEContactItem } from '../model/NEContactItem';
import { NEContactSection } from '../model/NEContactSection';
import { ContactViewModel } from '../viewmodel/ContactViewModel';
import { SubscriptionViewModel } from '../viewmodel/SubscriptionViewModel';

export class ContactViewHolderSection {
  inital: string
  items: ViewItem[]

  constructor(inital: string,
    items: ViewItem[]) {
    this.inital = inital
    this.items = items
  }
}

@Builder
export function ContactItemBuilder(params: NEContactItem) {
  Column() {
    Row() {
      if (params.avatarIcon) {
        Image(params.avatarIcon)
          .width(36)
          .height(36)
          .borderRadius(18)
          .margin({ left: 20 })
      }

      Text(params.title)
        .fontSize(14)
        .fontColor('#333333')
        .height(18)
        .margin({ left: params.avatarIcon ? 16 : 12, right: 12 })
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      if (params.unreadCount) {
        Text(params.unreadCount)
          .fontSize(12)
          .fontColor('#ffFFFFFF')
          .textAlign(TextAlign.Center)
          .backgroundColor('#ffF24957')
          .borderRadius(20)
          .height(18)
          .width(18 +
            (params.unreadCount.toString().length - 1) * 4)
          .margin({ right: 10 })
      }

      Image($r('app.media.arrow_right'))
        .width(4.92)
        .height(9.54)
        .margin({ right: 30 })

    }
    .alignSelf(ItemAlign.Center)
    .height(59)

    Row()
      .width('100%')
      .height(1)
      .backgroundColor('#F5F8FC')
      .margin({ left: 20 })
  }
  .width('100%')
  .height(60)
}

// 跳转页面入口函数
@Builder
export function ContactPageBuilder() {
  ContactPage()
}

@ComponentV2
export struct ContactPage {
  @Param pathStack: NavPathStack = new NavPathStack()
  @Param onUnreadApplicationChange?: (countString?: string) => void = undefined
  @Param onOpenDetail?: (info: NavPathInfo) => void = undefined
  /** 首屏内容就绪（首行已渲染或确认为空）时通知外层，用于撤掉覆盖式骨架 */
  @Param onContactReady?: () => void = undefined
  @Local viewModel: ContactViewModel = new ContactViewModel()
  // 通讯录列表按行物化：首屏只建一批，滚到底再追加，避免一次构建上万行
  private rowSource: ContactRowDataSource = new ContactRowDataSource()
  @Local subscriptViewModel: SubscriptionViewModel = new SubscriptionViewModel()
  @Local isFinishedInit: boolean = false
  // 数据是否已就绪：首次登录时好友要等 SDK 同步完成，期间用骨架屏占位，避免白屏/空态闪烁
  @Local contactLoading: boolean = true
  private contactReadyNotified: boolean = false
  @Local headerItems: NEContactItem[] = this.getContactHeaderItems()
  @Local selectedIndex: number = 0; // 用于指定字母导航的选择项
  loadData = async () => {
    try {
      const contactList = await this.viewModel.getFriendList()
      if (contactList !== undefined) {
        this.refreshRowSource()
        this.isFinishedInit = true
        // 同步未完成且没有本地好友时继续保持骨架，等 onLoginDataSyncChanged 补齐
        this.contactLoading = this.rowSource.totalCount() <= 0
      }
      await this.loadCombinedUnreadCount()
    } catch (err) {
      Logger.error('ContactKit', err)
    }
  }
  // List组件的scroller控制器：listScroller，用于控制联系人列表的滑动位置
  private listScroller: Scroller = new Scroller()
  private disposableBag: DisposableBag = new DisposableBag()
  private onFriendAddApplicationChanged = (application: V2NIMFriendAddApplication) => {
    this.loadCombinedUnreadCount()
  }
  private onTeamJoinActionInfoChanged = (actionInfo: V2NIMTeamJoinActionInfo) => {
    this.loadCombinedUnreadCount()
  }
  private onLoadFriendCache = () => {
    this.refreshRowSource()
    this.isFinishedInit = true;
    this.contactLoading = false
  }
  // 首屏可能在好友全量同步下发前就拉到空列表，同步完成后补拉一次
  private onLoginDataSyncChanged = (type: V2NIMDataSyncType, state: V2NIMDataSyncState,
    error?: V2NIMError) => {
    if (error !== undefined || type !== V2NIMDataSyncType.V2NIM_DATA_SYNC_TYPE_MAIN ||
      state !== V2NIMDataSyncState.V2NIM_DATA_SYNC_STATE_COMPLETED) {
      return
    }
    this.reloadFriendList()
  }

  private notifyContactReady(): void {
    if (this.contactReadyNotified) {
      return
    }
    this.contactReadyNotified = true
    this.onContactReady?.()
  }

  private async reloadFriendList(): Promise<void> {
    const contactList = await this.viewModel.refreshFriendList()
    if (contactList !== undefined) {
      this.refreshRowSource()
      this.isFinishedInit = true
    }
    // 同步已完成，无论有没有好友都不再显示骨架
    this.contactLoading = false
    if (this.rowSource.totalCount() <= 0) {
      this.notifyContactReady()
    }
  }

  async aboutToAppear(): Promise<void> {
    this.disposeEventListeners()
    this.disposableBag.addAll([
      FriendEventRepo.onFriendAddApplication(this.onFriendAddApplicationChanged),
      TeamEventRepo.onReceiveTeamJoinActionInfo(this.onTeamJoinActionInfoChanged),
      LoginEventRepo.onDataSync(this.onLoginDataSyncChanged)
    ])
    ContactRepo.listener.on('loadFriendCache', this.onLoadFriendCache)

    this.loadData()
  }

  // 骨架屏占位行数量（一屏多一点，进入通讯录瞬间就有内容，不再是白屏）
  private skeletonRows: number[] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]

  @Builder
  SkeletonRowBuilder(withHeader: boolean) {
    Column() {
      if (withHeader) {
        Row() {
          Row()
            .width(28)
            .height(12)
            .borderRadius(6)
            .backgroundColor('#EDEFF2')
        }
        .width('100%')
        .height(28)
        .padding({ left: 16 })
        .alignItems(VerticalAlign.Center)
      }
      Row() {
        Circle()
          .width(36)
          .height(36)
          .fill('#EDEFF2')
        Column() {
          Row()
            .width('45%')
            .height(12)
            .borderRadius(6)
            .backgroundColor('#EDEFF2')
          Row()
            .width('28%')
            .height(10)
            .borderRadius(5)
            .backgroundColor('#F4F5F7')
            .margin({ top: 8 })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: 12 })
      }
      .width('100%')
      .height(60)
      .padding({ left: 16, right: 16 })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(Color.White)
    }
    .width('100%')
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.End }) {
        Column() {
          NavigationTitleBuilder({
            title: $r('app.string.contact_title'),
            firstButtonIcon: $r('app.media.nav_search'),
            secondButtonIcon: $r('app.media.nav_add'),
            firstButtonAction: () => {
              this.openDetail({ name: RouteNames.SEARCH_PAGE })
            },
            secondButtonAction: () => {
              this.openDetail({
                name: RouteNames.ADD_FRIEND_PAGE
              })
            }
          })

          List({ scroller: this.listScroller }) {
            Repeat<NEContactItem>(this.headerItems).each((obj) => {
              ListItem() {
                ContactItemBuilder(obj.item)
              }
              .width('100%')
              .height(60)
              .backgroundColor(Color.White)
              .onClick(() => {
                const routeName = obj.item.routerUrl
                if (!routeName) {
                  return
                }
                this.openDetail({
                  name: routeName,
                  onPop: (popInfo: PopInfo) => {
                    // 返回时刷新合并的未读数
                    this.loadCombinedUnreadCount()
                  }
                })
              })
            })

            if (this.headerItems.length > 0) {
              ListItem() {
                Row()
                  .width('100%')
                  .height(6)
                  .backgroundColor('#EFF1F4')
              }
              .width('100%')
              .height(6)
            }

            if (this.contactLoading) {
              ForEach(this.skeletonRows, (item: number) => {
                ListItem() {
                  this.SkeletonRowBuilder(item % 3 === 0)
                }
                .width('100%')
              }, (item: number) => `skeleton-${item}`)
            } else if (this.viewModel.friendSection.totalCount() <= 0 && this.isFinishedInit) {
              ListItem() {
                CommonEmptyResult({
                  tips: $r('app.string.no_friend')
                })
                  .backgroundColor(Color.White)
              }
              .width('100%')
              .height(360)
              .backgroundColor(Color.White)
            } else {
              LazyForEach(this.rowSource, (row: ContactFlatRow) => {
                if (row.isHeader) {
                  ListItem() {
                    ListGroupHeader(row.initial)
                  }
                  .width('100%')
                } else {
                  ListItem() {
                    ViewItemBuilder({
                      avatarItem: new AvatarItem(row.friend?.user?.avatar, row.friend?.getAvatarName() ?? '',
                        AvatarColorUntil.getBackgroundColorById(row.friend?.user?.accountId ?? '')),
                      title: row.friend?.showName() ?? '',
                      itemHeight: 60,
                      titleIconSize: 36,
                      titleFontSize: 14,
                      onlineState:
                      (IMKitConfigCenter.enableShownOnlineState ?
                        (this.subscriptViewModel.getOnlineState(row.friend?.user?.accountId) ? true : false) : undefined)
                    })
                  }
                  .onAppear(() => {
                    this.notifyContactReady()
                    if (IMKitConfigCenter.enableShownOnlineState) {
                      this.subscriptViewModel.subscribeUserStatusBatch([row.friend?.user?.accountId ?? ''])
                    }
                  })
                  .onDisAppear(() => {
                    if (IMKitConfigCenter.enableShownOnlineState &&
                      this.subscriptViewModel.hasReachedSubscriptionLimit()) {
                      this.subscriptViewModel.unsubscribeUserStatus([row.friend?.user?.accountId ?? ''])
                    }
                  })
                  .width('100%')
                  .height(60)
                  .backgroundColor(Color.White)
                  .onClick(() => {
                    this.openDetail({
                      name: RouteNames.PERSON_INFO_PAGE,
                      param: row.friend?.user?.accountId
                    })
                  })
                }
              }, (row: ContactFlatRow) => row.isHeader ? `header-${row.initial}` : (row.friend?.user?.accountId ?? ''))
            }
          }
          .width('100%')
          .backgroundColor('#EFF1F4')
          .sticky(StickyStyle.Header)
          .cachedCount(7)
          .scrollBar(BarState.Off)
          // 获取联系人列表滑动位置的索引，并将索引通过selectedIndex同步给右侧字母导航
          .onScrollIndex((start: number, end: number, center: number) => {
            this.selectedIndex = this.getSelectedSectionIndex(start)
            // 接近已物化末尾时补下一批（滚动式加载）
            if (end >= this.rowSource.totalCount() - 5) {
              this.rowSource.loadMore()
            }
          })
        }
        .width('100%')
        .margin({ bottom: 58 })
        .backgroundColor('#EFF1F4')

        // 使用AlphabetIndexer组件实现右侧字母导航
        AlphabetIndexer({ arrayValue: this.viewModel.initalList, selected: 0 })
          .color('#666666')
          .selectedColor(Color.White)
          .selectedBackgroundColor('#337EFF')
          .usingPopup(true)
          .popupPosition({
            x: 30,
            y:
            (this.viewModel.initalList.length * 16 - 48) / 2
          })
          .margin({ right: 0 })
          .itemSize(16)
          .font({ size: 10 })// 指定字母导航的选择项为selectedIndex，完成跟联系人列表的同步
          .selected(this.selectedIndex)// 获取选中字母的索引值，通过listScroller控制列表滑动到对应索引位置
          .onSelect((index: number) => {
            const letter = this.viewModel.initalList[index]
            const targetRow = this.findFirstRowIndexOfLetter(letter)
            if (targetRow < 0) {
              return
            }
            // 跳转目标还没物化时，先把到该字母的行补齐
            this.rowSource.ensureLoadedTo(targetRow)
            this.listScroller.scrollToIndex(targetRow + this.getListHeaderOffset())
          })
      }
    }
    .hideTitleBar(true)
    .backgroundColor(Color.White)
    .onDisAppear(() => {
      this.viewModel.onDestroy()
    })
  }

  aboutToDisappear(): void {
    this.viewModel.onDestroy()
    this.disposeEventListeners()
  }

  private disposeEventListeners(): void {
    this.disposableBag.dispose()
    ContactRepo.listener.off('loadFriendCache', this.onLoadFriendCache)
  }

  private openDetail(info: NavPathInfo): void {
    if (this.onOpenDetail) {
      this.onOpenDetail(info)
      return
    }
    this.pathStack.pushPath(info)
  }

  /** 把分组的 section 拍平成「字母头 + 好友行」，只做引用不做深拷贝 */
  private buildFlatRows(): ContactFlatRow[] {
    const rows: ContactFlatRow[] = []
    const sections = this.viewModel.friendSection.contactSections
    sections.forEach((section: NEContactSection) => {
      rows.push(new ContactFlatRow(true, section.initial))
      section.contacts.contacts.forEach((friend: NEUserWithFriend) => {
        rows.push(new ContactFlatRow(false, section.initial, friend))
      })
    })
    return rows
  }

  private refreshRowSource(): void {
    this.rowSource.reset(this.buildFlatRows())
  }

  private findFirstRowIndexOfLetter(letter: string): number {
    if (letter.length <= 0) {
      return -1
    }
    const rows = this.rowSource.rows()
    for (let index = 0; index < rows.length; index++) {
      if (rows[index].isHeader && rows[index].initial === letter) {
        return index
      }
    }
    return -1
  }

  private getListHeaderOffset(): number {
    return this.headerItems.length + (this.headerItems.length > 0 ? 1 : 0)
  }

  private getSelectedSectionIndex(start: number): number {
    const sectionCount = this.viewModel.initalList.length
    if (sectionCount <= 0) {
      return 0
    }

    const sectionIndex = start - this.getListHeaderOffset()
    if (sectionIndex <= 0) {
      return 0
    }
    if (sectionIndex >= sectionCount) {
      return sectionCount - 1
    }
    return sectionIndex
  }

  private getContactHeaderItems(): NEContactItem[] {
    const items: NEContactItem[] = [
      // 合并的验证消息入口（包含好友验证和群验证）
      new NEContactItem($r('app.media.contact_validation_message'), $r('app.string.contact_validation_message'),
        'ValidationMessagePage', undefined, this.loadCombinedUnreadCount)
    ]
    items.push(
      new NEContactItem($r('app.media.contact_blocklist'), $r('app.string.contact_blocklist'), 'BlockListPage'),
    )
    if (IMKitConfigCenter.enableTeam) {
      items.push(
        new NEContactItem($r('app.media.contact_my_teams'), $r('app.string.contact_my_teams'), 'MyTeamsPage'),
      )
    }
    if (FeatureFlags.bot) {
      items.push(
        new NEContactItem($r('app.media.contact_my_bots'), $r('app.string.contact_my_bots'), 'MyBotsPage')
      )
    }
    if (IMKitConfigCenter.enableAI) {
      items.push(
        new NEContactItem($r('app.media.contact_ai_users'), $r('app.string.contact_ai_users'), 'AIUsersPage')
      )
    }
    return items
  }

  /**
   * 加载合并的未读数（好友验证 + 群验证）
   */
  private async loadCombinedUnreadCount() {
    try {
      // 获取好友验证未读数
      const friendUnreadCount = await this.viewModel.getUnreadApplication()
      // 获取群验证未读数
      const teamUnreadCount = await this.viewModel.getUnreadTeamVerify()
      // 合并未读数
      const totalUnreadCount = (Number(friendUnreadCount) || 0) + (Number(teamUnreadCount) || 0)
      const totalUnreadStr = totalUnreadCount > 0 ? String(totalUnreadCount) : undefined
      
      // 更新验证消息入口的未读数
      this.headerItems[0].unreadCount = totalUnreadStr
      
      // 通知 TabIndex 更新底部 Tab 红点
      if (this.onUnreadApplicationChange) {
        this.onUnreadApplicationChange(totalUnreadStr)
      }
    } catch (err) {
      Logger.error('ContactKit', err)
    }
  }
}
