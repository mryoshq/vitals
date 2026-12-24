import Testing
import RAM

struct RAMTests {
    @Test func parseProcess() {
        var process = ProcessReader.parseProcess("3127  lldb-rpc-server  611M")
        #expect(process.pid == 3127)
        #expect(process.name == "lldb-rpc-server")
        #expect(process.usage == 611 * Double(1024 * 1024))

        process = ProcessReader.parseProcess("7163* AutoCAD LT 2023  11G  ")
        #expect(process.pid == 7163)
        #expect(process.name == "AutoCAD LT 2023")
        #expect(process.usage == 11 * Double(1024 * 1024 * 1024))
    }

    @Test func binaryUnitsAndSuffixes() {
        #expect(ProcessReader.parseProcess("0  kernel_task  512B").usage == 512)
        #expect(ProcessReader.parseProcess("0  kernel_task  2K-").usage == 2048)
        #expect(ProcessReader.parseProcess("0  kernel_task  4099M").usage == 4_298_113_024)
        #expect(ProcessReader.parseProcess("0  kernel_task  4099M+").usage == 4_298_113_024)
        #expect(ProcessReader.parseProcess("0  kernel_task  4G+").usage == 4_294_967_296)
        #expect(ProcessReader.parseProcess("0  kernel_task  2T").usage == 2_199_023_255_552)
    }
}
