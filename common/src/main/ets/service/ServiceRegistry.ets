/*
 * 服务注册表：各域在自身 Index.ets 加载时注册实现，供 UI 通过接口取用。
 * 裁剪后缺失实现时回退 Default（空实现），调用方无需改动。
 */
export class ServiceRegistry {
  private static impls: Map<string, Object> = new Map()

  static register(key: string, impl: Object): void {
    ServiceRegistry.impls.set(key, impl)
  }

  static get<T>(key: string): T | undefined {
    return ServiceRegistry.impls.get(key) as T | undefined
  }

  static has(key: string): boolean {
    return ServiceRegistry.impls.has(key)
  }

  static unregister(key: string): void {
    ServiceRegistry.impls.delete(key)
  }

  static clear(): void {
    ServiceRegistry.impls.clear()
  }
}

/** 服务 key 常量，避免字符串散落 */
export class ServiceKeys {
  static readonly PROFILE_NAVIGATOR: string = 'IProfileNavigator'
  static readonly CONVERSATION_OPENER: string = 'IConversationOpener'
  static readonly AI_USER: string = 'IAIUserService'
  static readonly AIT: string = 'IAitService'
  static readonly TRANSLATE: string = 'ITranslateService'
}
