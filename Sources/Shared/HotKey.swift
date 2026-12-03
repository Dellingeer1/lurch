import Carbon.HIToolbox
import Foundation

/// Registro global de atajos usando Carbon (`RegisterEventHotKey`) sin requerir permisos de Accesibilidad.
@MainActor
public final class HotKey {
    private static let signature: OSType = 0x5350_4C54 // 'SPLT'

    private let keyCode: UInt32
    private let modifiers: UInt32
    private let hotKeyID: EventHotKeyID
    private let onPress: @MainActor () -> Void
    private let onRelease: (@MainActor () -> Void)?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    public init(
        keyCode: UInt32,
        modifiers: UInt32,
        id: UInt32,
        onPress: @escaping @MainActor () -> Void,
        onRelease: (@MainActor () -> Void)? = nil
    ) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        self.onPress = onPress
        self.onRelease = onRelease
    }

    /// Instala el manejador de eventos (pulsación y liberación) y registra el atajo configurado (modo no exclusivo).
    /// Devuelve `noErr` (0) si tuvo éxito o el código `OSStatus` del error.
    public func register() -> OSStatus {
        unregister()

        var eventTypes = [
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            ),
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyReleased)
            ),
        ]

        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else {
                return OSStatus(eventNotHandledErr)
            }

            var receivedID = EventHotKeyID()
            let paramStatus = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &receivedID
            )
            guard paramStatus == noErr else {
                return paramStatus
            }

            let eventKind = GetEventKind(eventRef)

            // Carbon entrega los eventos del atajo en el hilo principal.
            return MainActor.assumeIsolated {
                let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                guard receivedID.signature == hotKey.hotKeyID.signature,
                      receivedID.id == hotKey.hotKeyID.id else {
                    return OSStatus(eventNotHandledErr)
                }

                if eventKind == UInt32(kEventHotKeyPressed) {
                    hotKey.onPress()
                    return noErr
                }
                if eventKind == UInt32(kEventHotKeyReleased) {
                    hotKey.onRelease?()
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            }
        }

        let userData = Unmanaged.passUnretained(self).toOpaque()
        var handlerRef: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            eventTypes.count,
            &eventTypes,
            userData,
            &handlerRef
        )
        guard installStatus == noErr else {
            return installStatus
        }

        var registeredHotKey: EventHotKeyRef?
        let registerStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            OptionBits(0),
            &registeredHotKey
        )
        guard registerStatus == noErr else {
            if let handlerRef {
                RemoveEventHandler(handlerRef)
            }
            return registerStatus
        }

        eventHandlerRef = handlerRef
        hotKeyRef = registeredHotKey
        return noErr
    }

    /// Quita el atajo y su manejador de Carbon.
    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}
