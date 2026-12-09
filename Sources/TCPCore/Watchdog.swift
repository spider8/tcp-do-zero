import Foundation
import JavaScriptCore

/// Interrompe o JavaScript que passou do prazo.
///
/// Usa `JSContextGroupSetExecutionTimeLimit`, que existe no JavaScriptCore do sistema mas
/// não está no cabeçalho público; por isso é buscada com `dlsym`. O callback roda uma vez,
/// quando o prazo acaba: se ele devolver false o JavaScriptCore não arma de novo, então o
/// prazo é sempre o inteiro e o cancelamento é conferido entre um teste e outro.
final class Watchdog {
    private typealias ShouldTerminate = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?) -> Bool
    private typealias SetLimit = @convention(c) (OpaquePointer?, Double, ShouldTerminate?, UnsafeMutableRawPointer?) -> Void
    private typealias ClearLimit = @convention(c) (OpaquePointer?) -> Void

    private static let setLimit: SetLimit? = symbol("JSContextGroupSetExecutionTimeLimit")
    private static let clearLimit: ClearLimit? = symbol("JSContextGroupClearExecutionTimeLimit")

    private static func symbol<T>(_ name: String) -> T? {
        // RTLD_DEFAULT: o JavaScriptCore já está carregado no processo.
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    static var isAvailable: Bool { setLimit != nil }

    private let group: OpaquePointer?
    private(set) var fired = false

    init(context: JSContext) {
        group = JSContextGetGroup(context.jsGlobalContextRef)
    }

    func arm(seconds: TimeInterval) {
        fired = false
        let callback: ShouldTerminate = { _, info in
            if let info { Unmanaged<Watchdog>.fromOpaque(info).takeUnretainedValue().fired = true }
            return true
        }
        Self.setLimit?(group, seconds, callback, Unmanaged.passUnretained(self).toOpaque())
    }

    func disarm() {
        Self.clearLimit?(group)
    }
}
