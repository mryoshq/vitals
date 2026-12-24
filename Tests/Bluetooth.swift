import Cocoa
import Testing
import Kit
@testable import Bluetooth

struct BluetoothTests {
    private func device(address: String, name: String, vendorId: Int? = nil, productId: Int? = nil) -> BLEDevice {
        BLEDevice(address: address, name: name, uuid: nil, RSSI: 100, batteryLevel: [], isConnected: true, isPaired: true, vendorId: vendorId, productId: productId)
    }

    @Test func accessoryMatchingPriorityAndAmbiguity() {
        let keyboard = self.device(address: "90-9c-4a-b4-19-38", name: "AuM3 Keyboard")
        let accessory = bleDevice(name: "Magic Keyboard with Touch ID", address: "usb-keyboard", batteryLevel: [])
        let hid = bleDevice(name: accessory.name, address: keyboard.address, batteryLevel: [])
        #expect(DevicesReader.accessoryDeviceIndex(accessory, devices: [keyboard], hidDevices: [hid]) == 0)

        let first = self.device(address: "90-9c-4a-b4-19-38", name: "Keyboard")
        let second = self.device(address: "90-9c-4a-b4-19-39", name: "Keyboard")
        let addrAccessory = bleDevice(name: "Keyboard", address: "90:9C:4A:B4:19:39", batteryLevel: [])
        #expect(DevicesReader.accessoryDeviceIndex(addrAccessory, devices: [first, second], hidDevices: []) == 1)

        let ambiguous = [
            bleDevice(name: accessory.name, address: first.address, batteryLevel: []),
            bleDevice(name: accessory.name, address: second.address, batteryLevel: [])
        ]
        #expect(DevicesReader.accessoryDeviceIndex(accessory, devices: [first, second], hidDevices: ambiguous) == nil)
    }
}
