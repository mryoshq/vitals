import Testing
@testable import Sensors

struct FanCurveTests {
    @Test func targetRPMClampsBelowStartAndAboveMax() {
        #expect(FanCurveConfig.targetRPM(temperature: 40, startTemp: 55, maxTemp: 85, minRPM: 1350, maxRPM: 5350) == 1350)
        #expect(FanCurveConfig.targetRPM(temperature: 55, startTemp: 55, maxTemp: 85, minRPM: 1350, maxRPM: 5350) == 1350)
        #expect(FanCurveConfig.targetRPM(temperature: 85, startTemp: 55, maxTemp: 85, minRPM: 1350, maxRPM: 5350) == 5350)
        #expect(FanCurveConfig.targetRPM(temperature: 99, startTemp: 55, maxTemp: 85, minRPM: 1350, maxRPM: 5350) == 5350)
    }

    @Test func targetRPMLinearInterpolation() {
        #expect(FanCurveConfig.targetRPM(temperature: 70, startTemp: 55, maxTemp: 85, minRPM: 1350, maxRPM: 5350) == 3350)
        #expect(FanCurveConfig.targetRPM(temperature: 62.5, startTemp: 55, maxTemp: 85, minRPM: 1350, maxRPM: 5350) == 2350)
    }

    @Test func targetRPMGuardsInvalidBounds() {
        #expect(FanCurveConfig.targetRPM(temperature: .nan, startTemp: 55, maxTemp: 85, minRPM: 1350, maxRPM: 5350) == 1350)
        #expect(FanCurveConfig.targetRPM(temperature: 90, startTemp: 80, maxTemp: 70, minRPM: 1350, maxRPM: 5350) == 5350)
    }

    @Test func hysteresisDeadbandAndEndpoints() {
        #expect(FanCurveConfig.shouldApply(newRPM: 2000, lastAppliedRPM: nil, minRPM: 1350, maxRPM: 5350))
        #expect(!FanCurveConfig.shouldApply(newRPM: 2040, lastAppliedRPM: 2000, minRPM: 1350, maxRPM: 5350))
        #expect(FanCurveConfig.shouldApply(newRPM: 2075, lastAppliedRPM: 2000, minRPM: 1350, maxRPM: 5350))
        #expect(FanCurveConfig.shouldApply(newRPM: 1350, lastAppliedRPM: 1380, minRPM: 1350, maxRPM: 5350))
        #expect(FanCurveConfig.shouldApply(newRPM: 5350, lastAppliedRPM: 5310, minRPM: 1350, maxRPM: 5350))
        #expect(!FanCurveConfig.shouldApply(newRPM: 1350, lastAppliedRPM: 1350, minRPM: 1350, maxRPM: 5350))
    }

    @Test func powerTransitionPausesCurvesOnBatteryAndRestoresOnAC() {
        let pause = FanCurveController.evaluatePowerTransition(
            quietOnBatteryEnabled: true,
            wasOnBattery: false,
            isOnBattery: true,
            activeCurveFanIDs: [1, 0],
            suspendedFanIDs: []
        )
        #expect(pause == .pauseCurvesOnBattery([0, 1]))

        let stayQuiet = FanCurveController.evaluatePowerTransition(
            quietOnBatteryEnabled: true,
            wasOnBattery: true,
            isOnBattery: true,
            activeCurveFanIDs: [],
            suspendedFanIDs: [0, 1]
        )
        #expect(stayQuiet == .none)

        let restore = FanCurveController.evaluatePowerTransition(
            quietOnBatteryEnabled: true,
            wasOnBattery: true,
            isOnBattery: false,
            activeCurveFanIDs: [],
            suspendedFanIDs: [0, 1]
        )
        #expect(restore == .restoreCurvesOnAC([0, 1]))
    }
}
