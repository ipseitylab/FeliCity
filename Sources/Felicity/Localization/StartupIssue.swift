import Foundation
import FelicityContracts

/// These messages must remain available even when the resource bundle or
/// one of its language files is missing.
enum StartupIssue: Error, Equatable, CaseIterable {
    case integrity, language, graphics, world, unknown

    static func classify(_ error: Error) -> Self {
        if let issue = error as? Self { return issue }
        if let reason = error as? Violation {
            switch reason.description {
            case "gpu": return .graphics
            case "badFile", "invalidRoute", "populationDrift": return .world
            default: break
            }
        }
        if (error as NSError).domain.hasPrefix("MTL") { return .graphics }
        return .unknown
    }

    func message(chinese: Bool) -> String {
        switch self {
        case .integrity:
            chinese ? "无法验证游戏文件。请从可信来源重新安装游戏。"
                : "Game files could not be verified. Please reinstall from a trusted source."
        case .language:
            chinese ? "无法读取内置语言文件。请检查游戏是否完整，或重新安装游戏。"
                : "The built-in language files could not be loaded. Check the installation or reinstall the game."
        case .graphics:
            chinese ? "无法启动 Metal 图形引擎。请关闭占用大量显存的应用后重试，并检查系统是否支持 Metal。"
                : "Metal graphics could not start. Close graphics-intensive apps and try again. Check that your system supports Metal."
        case .world:
            chinese ? "无法载入内置城市。请检查游戏资源是否完整，或重新安装游戏。"
                : "The built-in city could not be loaded. Check the game resources or reinstall the game."
        case .unknown:
            chinese ? "游戏启动失败。请重新打开游戏。如果仍无法启动，请检查安装文件是否完整。"
                : "The game could not start. Reopen it and check the installation if the problem continues."
        }
    }
}
