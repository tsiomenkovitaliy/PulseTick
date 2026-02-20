//
//  AuthRepository.swift
//  PulseTickKit
//
//  Created by Vitalii Tsiomenko on 1/2/26.
//


public protocol AuthRepository: Sendable {
    func login(username: String, password: String) async throws -> User
    func currentUser() async throws -> User
}