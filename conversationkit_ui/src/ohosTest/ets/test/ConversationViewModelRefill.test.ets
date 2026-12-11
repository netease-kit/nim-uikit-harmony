import { describe, expect, it } from '@ohos/hypium'
import { ChatKitClient, CONVERSATION_GROUP_DEFAULT_ALL_KEY, CONVERSATION_GROUP_DEFAULT_AIT_KEY,
  CONVERSATION_GROUP_DEFAULT_UNREAD_KEY } from '@nimkit/chatkit'
import { V2NIMConversationType, V2NIMConversationOption } from '@nimsdk/base'
import { ConversationViewModel } from '../../../main/ets/viewmodel/ConversationViewModel'
import { ConversationGroupDefaultCounts, ConversationGroupInfo, ConversationGroupKind } from
  '../../../main/ets/model/ConversationGroupModel'
import { CloudConversationStrategy, ConversationItem, ConversationResult } from '../../../main/ets/strategy/ConversationStrategy'

class Gate<T> {
  resolve: (value: T) => void = (_value: T): void => {}
  promise: Promise<T> = new Promise<T>((resolve) => { this.resolve = resolve })
}
function group(key: string, kind: ConversationGroupKind): ConversationGroupInfo {
  return new ConversationGroupInfo(key, '', key, kind)
}
const UNREAD = group(CONVERSATION_GROUP_DEFAULT_UNREAD_KEY, ConversationGroupKind.UNREAD)
const ALL = group(CONVERSATION_GROUP_DEFAULT_ALL_KEY, ConversationGroupKind.ALL)
const AIT = group(CONVERSATION_GROUP_DEFAULT_AIT_KEY, ConversationGroupKind.AIT)
function unreadConversation(): ConversationItem {
  return { conversationId: 'unread-test', type: V2NIMConversationType.V2NIM_CONVERSATION_TYPE_P2P,
    stickTop: false, serverExtension: '', unreadCount: 1, mute: false, sortOrder: 1,
    createTime: 1, updateTime: 1, lastReadTime: 0 } as ConversationItem
}
class PagingStrategy extends CloudConversationStrategy {
  calls: number[] = []
  firstPage: Gate<boolean> = new Gate<boolean>()
  unreadAtPage: number = 11
  finishAtPage: number = 20
  returnNullAtPage: number = -1
  async getConversationListByOption(_offset: number, _limit: number,
    _option: V2NIMConversationOption): Promise<ConversationResult | undefined> {
    const conversation = unreadConversation();
    (conversation as Object as Record<string, Object>)['groupIds'] = ['custom-test']
    return { offset: 1, finished: false, conversationList: [conversation] } as ConversationResult
  }
  async getConversationList(offset: number, _limit: number): Promise<ConversationResult | null> {
    this.calls.push(offset)
    const page = this.calls.length
    if (page === 1) await this.firstPage.promise
    if (page === this.returnNullAtPage) return null
    return { offset: offset + 1, finished: page >= this.finishAtPage,
      conversationList: page === this.unreadAtPage ? [unreadConversation()] : [] } as ConversationResult
  }
}
function setValue(target: Object, name: string, value: Object): void {
  (target as Record<string, Object>)[name] = value
}
function setMethod(target: Object, name: string, method: Function): void {
  (target as Record<string, Function>)[name] = method
}
function createViewModel(strategy: PagingStrategy): ConversationViewModel {
  const originalConnectBroken = ChatKitClient.connectBroken
  setMethod(ChatKitClient, 'connectBroken', (): boolean => false)
  let vm: ConversationViewModel
  try { vm = new ConversationViewModel(strategy) } finally { setMethod(ChatKitClient, 'connectBroken', originalConnectBroken) }
  vm.isFinishedSyncLoad = true
  setValue(vm, 'hasLoadedNonMutedUnreadCount', true)
  setValue(vm, 'nonMutedUnreadCount', 1)
  // 仅隔离资料补全与首屏上报；保留真实分页、合并、过滤与补拉调度。
  setMethod(vm, 'resolveConversationDisplayInfo', (item: ConversationItem): ConversationItem => item)
  setMethod(vm, 'ensureP2PUserInfo', (): void => {})
  setMethod(vm, 'reportConversationListCount', (): void => {})
  return vm
}
function tick(): Promise<void> {
  return new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 0) })
}
export default function conversationViewModelRefillTest(): void {
  describe('ConversationViewModelRefillTest', (): void => {
    it('reenter_unread_queues_new_budget_after_old_refill', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      const vm = createViewModel(strategy)
      const first = vm.selectConversationGroup(UNREAD)
      await vm.selectConversationGroup(ALL)
      const second = vm.selectConversationGroup(UNREAD)
      let secondSettled = false
      const observed = second.then((): void => { secondSettled = true })
      await tick()
      const settledBeforePage = secondSettled
      strategy.firstPage.resolve(true)
      await Promise.all([first, observed])
      expect(settledBeforePage).assertFalse()
      expect(strategy.calls.length).assertEqual(11)
      expect(vm.data.totalCount()).assertEqual(1)
      expect(vm.isRefillingGroup).assertFalse()
    })
    it('switching_to_all_stops_stale_refill_after_inflight_page', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      const vm = createViewModel(strategy)
      const first = vm.selectConversationGroup(UNREAD)
      await vm.selectConversationGroup(ALL)
      const loadingAll = vm.isRefillingGroup
      strategy.firstPage.resolve(true)
      await first
      expect(loadingAll).assertFalse()
      expect(strategy.calls.length).assertEqual(1)
      expect(vm.selectedConversationGroupKey).assertEqual(CONVERSATION_GROUP_DEFAULT_ALL_KEY)
    })
    it('repeated_unread_click_waits_without_concurrent_page_requests', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      strategy.unreadAtPage = 2
      const vm = createViewModel(strategy)
      const first = vm.selectConversationGroup(UNREAD)
      const second = vm.selectConversationGroup(UNREAD)
      await tick()
      expect(strategy.calls.length).assertEqual(1)
      strategy.firstPage.resolve(true)
      await Promise.all([first, second])
      expect(strategy.calls.length).assertEqual(2)
      expect(strategy.calls[0]).assertEqual(0)
      expect(strategy.calls[1]).assertEqual(1)
      expect(vm.data.totalCount()).assertEqual(1)
    })
    it('reenter_after_budget_exhaustion_continues_shared_offset', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      const vm = createViewModel(strategy)
      strategy.firstPage.resolve(true)
      await vm.selectConversationGroup(UNREAD)
      expect(strategy.calls.length).assertEqual(10)
      await vm.selectConversationGroup(ALL)
      await vm.selectConversationGroup(UNREAD)
      expect(strategy.calls.length).assertEqual(11)
      expect(strategy.calls[10]).assertEqual(10)
      expect(vm.data.totalCount()).assertEqual(1)
    })
    it('finished_pagination_does_not_retry_on_reentry', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      strategy.finishAtPage = 1
      const vm = createViewModel(strategy)
      const first = vm.selectConversationGroup(UNREAD)
      await vm.selectConversationGroup(ALL)
      const second = vm.selectConversationGroup(UNREAD)
      strategy.firstPage.resolve(true)
      await Promise.all([first, second])
      await vm.selectConversationGroup(UNREAD)
      expect(strategy.calls.length).assertEqual(1)
      expect(vm.isFinished).assertTrue()
      expect(vm.isRefillingGroup).assertFalse()
    })
    it('stale_unread_refill_finished_does_not_block_ait_refill', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      strategy.finishAtPage = 1
      const vm = createViewModel(strategy)
      setMethod(vm, 'getDefaultConversationGroupCounts', (): ConversationGroupDefaultCounts =>
        new ConversationGroupDefaultCounts(1, 1, 1))

      const unread = vm.selectConversationGroup(UNREAD)
      const ait = vm.selectConversationGroup(AIT)
      strategy.firstPage.resolve(true)
      await Promise.all([unread, ait])

      expect(strategy.calls.length).assertEqual(2)
      expect(vm.selectedConversationGroupKey).assertEqual(CONVERSATION_GROUP_DEFAULT_AIT_KEY)
    })

    it('stale_ait_refill_finished_does_not_block_unread_refill', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      strategy.finishAtPage = 1
      const vm = createViewModel(strategy)
      setMethod(vm, 'getDefaultConversationGroupCounts', (): ConversationGroupDefaultCounts =>
        new ConversationGroupDefaultCounts(1, 1, 1))

      const ait = vm.selectConversationGroup(AIT)
      const unread = vm.selectConversationGroup(UNREAD)
      strategy.firstPage.resolve(true)
      await Promise.all([ait, unread])

      expect(strategy.calls.length).assertEqual(2)
      expect(vm.selectedConversationGroupKey).assertEqual(CONVERSATION_GROUP_DEFAULT_UNREAD_KEY)
    })

    it('stale_refill_empty_result_does_not_change_new_group_state', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      strategy.finishAtPage = 2
      strategy.unreadAtPage = 2
      strategy.returnNullAtPage = 1
      const vm = createViewModel(strategy)
      setMethod(vm, 'getDefaultConversationGroupCounts', (): ConversationGroupDefaultCounts =>
        new ConversationGroupDefaultCounts(1, 1, 1))

      const unread = vm.selectConversationGroup(UNREAD)
      const ait = vm.selectConversationGroup(AIT)
      strategy.firstPage.resolve(true)
      await Promise.all([unread, ait])

      expect(strategy.calls.length).assertEqual(2)
      expect(vm.selectedConversationGroupKey).assertEqual(CONVERSATION_GROUP_DEFAULT_AIT_KEY)
      expect(vm.isRefillingGroup).assertFalse()
    })
    it('unread_refill_waits_for_ordinary_page_and_continues_after_it', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      strategy.unreadAtPage = 2
      const vm = createViewModel(strategy)
      const ordinaryPage = vm.loadMoreConversation(true)
      const selected = vm.selectConversationGroup(UNREAD)
      let settled = false
      const observed = selected.then((): void => { settled = true })
      await tick()
      const settledBeforePage = settled
      strategy.firstPage.resolve(true)
      await Promise.all([ordinaryPage, observed])
      expect(settledBeforePage).assertFalse()
      expect(strategy.calls.length).assertEqual(2)
      expect(vm.data.totalCount()).assertEqual(1)
      expect(vm.isRefillingGroup).assertFalse()
    })
    it('stale_default_page_does_not_finish_selected_custom_group', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      strategy.finishAtPage = 1
      const vm = createViewModel(strategy)
      const first = vm.selectConversationGroup(UNREAD)
      await vm.selectConversationGroup(new ConversationGroupInfo('custom-test', 'custom-test',
        'custom-test', ConversationGroupKind.CUSTOM))
      const customWasUnfinished = !vm.isFinished
      strategy.firstPage.resolve(true)
      await first
      expect(customWasUnfinished).assertTrue()
      expect(vm.selectedConversationGroupKey).assertEqual('custom-test')
      expect(vm.isFinished).assertFalse()
      expect(vm.data.totalCount()).assertEqual(1)
      expect(vm.isRefillingGroup).assertFalse()
    })
    it('ait_and_zero_unread_badges_do_not_start_refill', 0, async (): Promise<void> => {
      const strategy = new PagingStrategy()
      const vm = createViewModel(strategy)
      await vm.selectConversationGroup(AIT)
      setValue(vm, 'nonMutedUnreadCount', 0)
      await vm.selectConversationGroup(UNREAD)
      expect(strategy.calls.length).assertEqual(0)
      expect(vm.isRefillingGroup).assertFalse()
    })
  })
}
