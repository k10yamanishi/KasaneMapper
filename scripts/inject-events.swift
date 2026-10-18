#!/usr/bin/env swift
// 開発用: Debug ビルドの Kasane Mapper の書類ウィンドウへ、マウスとキーの操作を送る (App/Debug/DebugEventInjector.swift)。
// アプリを前面に出さずにドラッグ系の操作を自動で確かめるために使う。座標はウィンドウ左上原点のポイント。
//   scripts/inject-events.swift "down 665 208; drag 700 220; drag 760 245; up 760 245"
import Foundation

guard CommandLine.arguments.count > 1 else {
    print("usage: inject-events.swift \"down x y; drag x y; up x y; click x y [count]; move x y; key name [shift|cmd|alt]; wait s\"")
    exit(1)
}
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("com.kasanemapper.debug.inject"),
    object: CommandLine.arguments[1],
    userInfo: nil,
    deliverImmediately: true
)
