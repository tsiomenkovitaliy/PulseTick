//
//  User.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


public struct User: Sendable, Equatable {
    public let id: String
    public let username: String

    public init(id: String, username: String) {
        self.id = id
        self.username = username
    }
}