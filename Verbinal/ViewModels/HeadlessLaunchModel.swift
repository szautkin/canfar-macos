// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation

/// Owns the state and launch action for the Headless tab on the
/// dashboard's launch form. Distinct from `SessionLaunchModel` because
/// the user-visible surface is meaningfully different (cmd / args /
/// replicas instead of session-type) and the launch path goes through
/// `HeadlessService`, not `SessionService`.
///
/// The image catalogue is borrowed read-only from the parent
/// `SessionLaunchModel.images(forType: "headless")` — single fetch,
/// shared across both tabs.
@Observable
@MainActor
final class HeadlessLaunchModel {
    /// Launching, on the activity bar, by the rule an assistant's launches follow too.
    private let launches: HeadlessLaunches
    private let recentLaunchStore: RecentLaunchStore

    // MARK: - Form state

    var sessionName: String = ""
    var selectedProject: String = ""
    var selectedImage: ParsedImage?
    var cmd: String = ""
    var args: String = ""
    var replicas: Int = 1
    var resourceType: String = "flexible" // "flexible" or "fixed"
    var cores: Int = 2
    var ram: Int = 8
    var gpus: Int = 0
    /// What the platform offers in GPUs (plan 41), as the form has it: a
    /// count it no longer offers is cleared.
    var gpuOffer: GPUOffer = .none {
        didSet { if !gpuOffer.allows(gpus) { gpus = 0 } }
    }

    // MARK: - Status

    /// A launch: under way, launched (its job ids), or why not — the form's
    /// own checks too (plan 38).
    private(set) var launchPhase: Phase<[String]> = .idle
    var isLaunching: Bool { launchPhase.isWorking }
    var launchSuccess: Bool { if case .ready = launchPhase { true } else { false } }
    var launchStatus: String = ""
    /// Session ids returned by the most recent launch. May be partial
    /// after a `partialReplicaFailure` — `launchPhase`'s problem explains.
    private(set) var lastLaunchedJobIDs: [String] = []

    init(headlessService: HeadlessService, recentLaunchStore: RecentLaunchStore, tasks: TaskRegistry = .shared) {
        self.launches = HeadlessLaunches(service: headlessService, tasks: tasks)
        self.recentLaunchStore = recentLaunchStore
    }

    // MARK: - External image selection

    /// Drive the form's image (and project) from a single
    /// `ParsedImage`. Mirrors `SessionLaunchModel.applyImageSelection`
    /// so external surfaces (Canfar Images widget, agent tools)
    /// can populate either form via a uniform call. Headless has
    /// no type cascade — there's only one type — so the function
    /// is a thin assignment plus the project sync.
    func applyImageSelection(_ image: ParsedImage) {
        if !image.project.isEmpty, selectedProject != image.project {
            selectedProject = image.project
        }
        selectedImage = image
    }

    /// Sets the form's resources as its Flexible / Fixed and steppers would:
    /// show_launch_form on the Headless tab.
    func apply(_ asked: LaunchResources) {
        if let type = asked.resolvedType { resourceType = type }
        if let cores = asked.cores { self.cores = cores }
        if let ram = asked.ram { self.ram = ram }
        if let gpus = asked.gpus { self.gpus = gpus }
    }

    /// Keeps the picked image one that its project's list holds: else the list's first.
    func followProject(in imagesByProject: [String: [ParsedImage]]) {
        let images = imagesByProject[selectedProject] ?? []
        if let selectedImage, images.contains(selectedImage) { return }
        selectedImage = images.first
    }

    /// With nothing picked yet: the first project's first image, as the Standard form starts.
    func chooseFirst(in imagesByProject: [String: [ParsedImage]]) {
        guard selectedProject.isEmpty, selectedImage == nil, let project = imagesByProject.keys.sorted().first else { return }
        selectedProject = project
        selectedImage = imagesByProject[project]?.first
    }

    /// The catalogue changed under the form: an image gone from it is not launched.
    func follow(_ imagesByProject: [String: [ParsedImage]]) {
        if selectedProject.isEmpty { chooseFirst(in: imagesByProject) } else { followProject(in: imagesByProject) }
    }

    /// What the last launch said, put away when the form opens again.
    func clearOutcome() {
        guard !isLaunching else { return }
        launchPhase = .idle
        launchStatus = ""
    }

    // MARK: - Validation

    var canLaunch: Bool {
        !isLaunching &&
        !sessionName.trimmingCharacters(in: .whitespaces).isEmpty &&
        selectedImage != nil &&
        !cmd.trimmingCharacters(in: .whitespaces).isEmpty &&
        replicas >= 1
    }

    // MARK: - Launch

    func launch() async {
        guard !isLaunching else { return }
        let trimmedName = sessionName.trimmingCharacters(in: .whitespaces)
        let trimmedCmd = cmd.trimmingCharacters(in: .whitespaces)
        let trimmedArgs = args.trimmingCharacters(in: .whitespaces)

        func refuse(_ message: String) { launchPhase.fail(Problem(.refused, message, retry: false)) }
        guard !trimmedName.isEmpty else { return refuse(String(localized: "Job name is required")) }
        guard let image = selectedImage else { return refuse(String(localized: "Please select an image")) }
        guard !trimmedCmd.isEmpty else { return refuse(String(localized: "Command is required")) }
        guard replicas >= 1 else { return refuse(String(localized: "Replicas must be at least 1")) }
        // The longest name the platform gets is the last replica's.
        guard SessionNameRule.problem(HeadlessService.replicaName(trimmedName, replicas - 1, of: replicas)) == nil else {
            return refuse(String(localized: "A session's name is at most \(SessionNameRule.maxLength) characters."))
        }

        let attempt = launchPhase.begin()
        launchStatus = String(localized: "Launching headless job…")

        let isFixed = resourceType == "fixed"
        let params = HeadlessLaunchParams(
            name: trimmedName,
            image: image.id,
            cmd: trimmedCmd,
            args: trimmedArgs.isEmpty ? nil : trimmedArgs,
            env: [],
            cores: isFixed ? cores : nil,
            ram:   isFixed ? ram   : nil,
            gpus:  isFixed && gpus > 0 ? gpus : nil,
            replicas: replicas
        )

        do {
            let ids = try await launches.launch(params)
            lastLaunchedJobIDs = ids
            launchPhase.finish(attempt, with: .success(ids))
            launchStatus = ids.count == 1
                ? String(localized: "Headless job launched (id=\(ids[0]))")
                : String(localized: "\(ids.count) headless replicas launched")
            persistRecentLaunches(ids: ids, params: params, image: image)
        } catch let HeadlessLaunchError.partialReplicaFailure(launchedIDs, failedIdx, message) {
            lastLaunchedJobIDs = launchedIDs
            launchPhase.finish(attempt, with: .failure(Problem(.other, HeadlessLaunchError.partialReplicaFailure(
                launchedIDs: launchedIDs, failedAtIndex: failedIdx, underlyingMessage: message).localizedDescription)))
            launchStatus = String(localized: "Partial launch — see error below")
            persistRecentLaunches(ids: launchedIDs, params: params, image: image)
        } catch {
            launchPhase.finish(attempt, with: .failure(error))
            launchStatus = String(localized: "Launch failed")
        }
    }

    // MARK: - Reset

    func resetForm() {
        sessionName = ""
        cmd = ""
        args = ""
        replicas = 1
        // Keep selectedProject / selectedImage — typical user pattern is
        // launching the same image with different cmds.
        launchPhase = .idle
        launchStatus = ""
    }

    // MARK: - Recent launches

    private func persistRecentLaunches(
        ids: [String],
        params: HeadlessLaunchParams,
        image: ParsedImage
    ) {
        // One RecentLaunch entry per launched replica, under the name the
        // platform got. Headless launches use the type "headless".
        for replica in ids.indices {
            let launch = RecentLaunch(
                name: HeadlessService.replicaName(params.name, replica, of: params.replicas),
                type: "headless",
                image: image.id,
                imageLabel: image.label,
                project: selectedProject,
                resourceType: params.cores != nil ? "fixed" : "flexible",
                cores: params.cores ?? 0,
                ram: params.ram ?? 0,
                gpus: params.gpus ?? 0,
                launchedAt: Date()
            )
            recentLaunchStore.save(launch)
        }
    }
}
