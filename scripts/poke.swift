// Drives a debug build of Ledge: swift scripts/poke.swift <command>
// Commands: expand, collapse, settings[:general|:island|:help],
//           menubar[:off],
//           drop[:over|:launch|:end], airdrop[:sent|:failed],
//           snaplevels:<prefix>
import Foundation

let command = CommandLine.arguments.dropFirst().first ?? ""
DistributedNotificationCenter.default().postNotificationName(.init("app.ledge.debug"), object: command, userInfo: nil, deliverImmediately: true)
