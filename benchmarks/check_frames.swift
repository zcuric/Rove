// Compile this file with navigation.swift as main.swift and -D CHECK_FRAMES.
// The fixtures represent display frames. No windows or permissions required.
func verifyFrameTimings() throws {
    let list = [UInt8](repeating: 225, count: 300)
    let empty = [UInt8](repeating: 25, count: 300)
    let blank = [UInt8](repeating: 40, count: 150)
    let name = (0..<150).map { $0 % 4 == 0 ? UInt8(220) : UInt8(40) }
    let different = (0..<150).map { $0 % 4 == 1 ? UInt8(220) : UInt8(40) }
    let child = Frame(ms: 9, luma: list, label: blank)
    let cleared = Frame(ms: 13, luma: empty, label: blank)
    let visible = Frame(ms: 22, luma: empty, label: name)
    let late = Frame(ms: 42, luma: empty, label: name)
    let first = try Timing.measure([child, cleared, visible, late], start: 10, returningTo: name)
    precondition(first.listMS == 3 && first.labelMS == 12 && first.elapsed == 12)
    let oldRows = Frame(ms: 13, luma: list, label: name)
    let second = try Timing.measure([child, oldRows, late], start: 10, returningTo: name)
    precondition(second.listMS == 32 && second.labelMS == 3 && second.elapsed == 32)
    let flicker = Frame(ms: 25, luma: empty, label: blank)
    let third = try Timing.measure([child, visible, flicker, late], start: 10, returningTo: name)
    precondition(third.elapsed == 32)
    for wrong in [blank, different, Array(name.dropFirst())] {
        do {
            _ = try Timing.measure(
                [child, Frame(ms: 20, luma: empty, label: wrong)], start: 10, returningTo: name)
            preconditionFailure("Accepted an invalid parent label")
        } catch Failure.invalidTransition {}
    }
    let open = try Timing.measure([child, cleared, visible], start: 10, returningTo: nil)
    precondition(open.elapsed == 3)
    print("Verified late text, late rows, flicker, blank, wrong and incomplete labels, and normal opens.")
}
