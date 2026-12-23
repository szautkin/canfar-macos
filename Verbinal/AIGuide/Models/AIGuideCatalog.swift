// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle U4 (FindabilityOracleTests): read docs/oracles.md before changing it.

import Foundation
import VerbinalKit

/// Static grouping of the built-in MCP tools into logical categories for the AI
/// Guide UI. The mapping is keyed by tool name; any tool not listed falls into
/// ``guides`` — the person's own, so never silently dropped from the screen (a
/// test holds every built-in tool to an area of its own).
enum AIGuideCatalog {

    /// One widget's worth of tools.
    struct Category: Identifiable, Sendable, Equatable {
        let id: String
        let title: String
        let systemImage: String
        /// One-line tile copy for the launchpad (UI only; no logic, no MCP).
        let summary: String
        /// Where its part of the app is, for the tools only (`list_apps`,
        /// `describe_app`): the screen `navigate_to` takes and where on it —
        /// what the tile need not say (plan 95 U4). English; never shown.
        var place: String? = nil

        /// Its title and summary as the screen shows them, in the person's
        /// language; `title` stays English for the tools that name it
        /// (list_apps). Both were English on a French Mac (QA 82, G6).
        var shownTitle: String { Bundle.main.localizedString(forKey: title, value: title, table: nil) }
        var shownSummary: String { Bundle.main.localizedString(forKey: summary, value: summary, table: nil) }
    }

    /// Ordered categories — the order the widgets render top-to-bottom.
    static let categories: [Category] = [
        Category(id: "foundational", title: "Foundational",      systemImage: "info.circle",
                 summary: "App identity, auth, service health, and current view."),
        Category(id: "search",       title: "Search & Archive",   systemImage: "magnifyingglass",
                 summary: "Find observations in CADC and VizieR, then fetch their data.",
                 place: "The Search screen (navigate_to search): the Search tab's form (Observation, Spatial, Temporal, Spectral, and Additional Constraints), the Results and ADQL tabs, and the side panel with Recent Searches and Saved Queries."),
        Category(id: "queries",      title: "Saved Queries",      systemImage: "bookmark",
                 summary: "Save, recall, and edit reusable ADQL queries.",
                 place: "The Saved Queries box in the Search screen's side panel (navigate_to search), on every tab."),
        Category(id: "research",     title: "Research & Notes",   systemImage: "note.text",
                 summary: "Inspect downloaded observations and their notes.",
                 place: "The Research screen (navigate_to research): its Downloads list, and each observation's files and notes."),
        Category(id: "downloads",    title: "Downloads",          systemImage: "arrow.down.circle",
                 summary: "Pull observations into the local research archive.",
                 place: "The Research screen (navigate_to research), whose Downloads list shows what came down."),
        Category(id: "fits",         title: "FITS",               systemImage: "square.stack.3d.up",
                 summary: "Read FITS headers and WCS; open, steer, and probe the viewer.",
                 place: "The FITS Viewer screen (navigate_to fitsViewer): an image a tab; with none open, the files RECENTLY OPENED."),
        Category(id: "spectra",      title: "Spec Viewer",        systemImage: "chart.xyaxis.line",
                 summary: "Open spectra, read what was read, and steer the plot: units, range, band.",
                 place: "The Spec Viewer screen (navigate_to specViewer): the plot and its sources; with none open, the spectra RECENTLY OPENED."),
        Category(id: "analysis",     title: "Remote Analysis",    systemImage: "function",
                 summary: "Projects, and the analyses run on CANFAR: check, run and read them; steer Remote Analysis's screen."),
        Category(id: "cube",         title: "Cube Viewer",        systemImage: "cube.transparent",
                 summary: "Open, steer, and probe the 3D spectral-cube viewer.",
                 place: "The Cube Viewer screen (navigate_to cubeViewer): a cube a tab; with none open, the cubes RECENTLY OPENED."),
        Category(id: "storage",      title: "Storage (VOSpace)",  systemImage: "externaldrive",
                 summary: "Browse, read, upload, and tidy files in VOSpace.",
                 place: "The Storage screen (navigate_to storage); the quota is also the Portal screen's Storage card (navigate_to portal)."),
        Category(id: "sessions",     title: "Sessions",           systemImage: "desktopcomputer",
                 summary: "Launch and manage interactive compute sessions.",
                 place: "The Portal screen (navigate_to portal): its Platform Load card, Active Sessions and Recent Launches."),
        Category(id: "headless",     title: "Headless / Batch",   systemImage: "terminal",
                 summary: "Submit batch jobs and follow their logs and events.",
                 place: "The Portal screen's Batch Jobs card (navigate_to portal), and its Jobs & History."),
        Category(id: "discovery",    title: "Image Discovery",    systemImage: "shippingbox",
                 summary: "Find images by the packages they contain.",
                 place: "The Portal screen's Canfar Images list (navigate_to portal), and Settings ▸ Image Discovery."),
        Category(id: "compute",      title: "AI Compute",         systemImage: "cpu",
                 summary: "Run agent-authored code on a warm remote session.",
                 place: "The Remote Compute screen (navigate_to remoteCompute): its session, and its Runs."),
        Category(id: "navigation",   title: "View & Navigation",  systemImage: "rectangle.3.group",
                 summary: "Steer the app's views and focus the search field."),
        Category(id: "control",      title: "Agent Control",      systemImage: "slider.horizontal.3",
                 summary: "Inspect and withdraw the agent's pending proposals.",
                 place: "Pending changes, in the toolbar; and the AI Guide screen (navigate_to aiGuide): My Guides, and every tool's description."),
        Category(id: "workflows",    title: "Workflows",          systemImage: "checklist",
                 summary: "Follow and author reusable research protocols.",
                 place: "The Workflows screen (navigate_to workflows): TEMPLATES, MY WORKFLOWS, and the steps of the one chosen."),
        Category(id: "sessionLog",   title: "Session Log",        systemImage: "list.bullet.rectangle",
                 summary: "What happened in each assistant session, why, and how long: read, explain, export, delete."),
    ]

    /// Fallback bucket for any tool not explicitly categorized.
    ///
    /// The person's own guide tools: every built-in tool has its area (a
    /// test holds them to it), so a tool in none is one they wrote (plan 30 N1).
    static let guides = Category(id: "guides", title: "Your guide tools", systemImage: "book.closed",
                                 summary: "The instruction tools you wrote in the AI Guide: each answers with your text.")

    /// All categories including the person's guides, for iteration in the view.
    static let allCategories: [Category] = categories + [guides]

    private static let categoriesByID = Dictionary(uniqueKeysWithValues: allCategories.map { ($0.id, $0) })

    static func category(forID id: String) -> Category? { categoriesByID[id] }

    /// Tool name → category id. Authored from the composition in
    /// `AppState+AgentTools.makeAgentTools()`; kept here so the grouping lives
    /// next to the rest of the AI Guide model layer.
    private static let categoryByTool: [String: String] = [
        // Foundational
        "describe_app": "foundational",
        "list_apps": "foundational",
        "search_tools": "foundational",
        "man": "foundational",
        "copy_to_clipboard": "foundational",
        "list_ui_targets": "navigation",
        "point_at_ui": "navigation",
        "show_ui_hints": "navigation",
        "clear_ui_hints": "navigation",
        "select_ui": "navigation",
        "open_ui": "navigation",
        "close_ui": "navigation",
        "capture_view": "navigation",
        "open_settings": "navigation",
        "close_settings": "navigation",
        "get_auth_state": "foundational",
        "get_current_view": "foundational",
        "list_activity": "foundational",
        "pause_activity": "foundational",
        "resume_activity": "foundational",
        "retry_activity": "foundational",
        "get_service_health": "foundational",
        // Search & Archive
        "search_observations": "search",
        "export_search_results": "search",
        "load_recent_search": "search",
        "vizier_cone_search": "search",
        "set_catalogue_mirrors": "search",
        "check_catalogue_mirrors": "search",
        "resolve_target": "search",
        "get_observation_caom2": "search",
        "get_data_links": "search",
        "get_preview_image": "search",
        "list_recent_searches": "search",
        "rename_recent_search": "search",
        "remove_recent_search": "search",
        "clear_recent_searches": "search",
        // Search form/results control (Windows wire names + Mac aliases)
        "get_search_form": "search",
        "set_search_form": "search",
        "run_search": "search",
        "reset_search_form": "search",
        "cancel_search": "search",
        "describe_tap_schema": "search",
        "validate_adql_query": "search",
        "get_search_constraints": "search",
        "get_data_train_options": "search",
        "set_search_constraints": "search",
        "refresh_data_train": "search",
        "set_adql_query": "search",
        "set_adql_editor": "search",
        "execute_adql_query": "search",
        "select_search_tab": "search",
        "quick_search": "search",
        "get_search_results": "search",
        "set_search_results_view": "search",
        "set_results_view": "search",
        "open_observation_detail": "search",
        "show_search_row_detail": "search",
        "show_observation_detail": "search",
        // Saved Queries
        "list_saved_queries": "queries",
        "run_saved_query": "queries",
        "load_saved_search": "queries",
        "get_saved_query": "queries",
        "save_query": "queries",
        "update_saved_query": "queries",
        "delete_saved_query": "queries",
        // Research & Notes
        "list_downloaded_observations": "research",
        "export_research_bundle": "research",
        "get_downloaded_observation": "research",
        "save_observation_to_research": "research",
        "remove_downloaded_file": "research",
        "send_research_file_to_storage": "research",
        "get_research_file_from_storage": "research",
        "remove_research_file_from_mac": "research",
        "show_move_to": "research",
        "get_move_to_view": "research",
        "move_research_files": "research",
        "remove_research_file_from_storage": "research",
        "show_research_observation": "research",
        "get_cutout_options": "downloads",
        "download_cutout": "downloads",
        "show_cutout_editor": "downloads",
        "show_launch_form": "sessions",
        "get_observation_notes": "research",
        "update_observation_note": "research",
        "bulk_update_observation_notes": "research",
        // Downloads
        "download_observation": "downloads",
        "download_observations_bulk": "downloads",
        "delete_downloaded_observation": "downloads",
        "clear_research_archive": "downloads",
        // FITS
        "get_fits_header": "fits",
        "get_fits_wcs": "fits",
        "get_fits_spectrum": "fits",
        "open_fits_file": "fits",
        "choose_viewer": "fits",
        "get_fits_view": "fits",
        "set_fits_view": "fits",
        "fits_goto_coordinate": "fits",
        "probe_fits_pixel": "fits",
        "get_fits_image": "fits",
        "annotate_fits": "fits",
        "list_fits_annotations": "fits",
        "update_annotation": "fits",
        "select_annotation": "fits",
        "remove_annotation": "fits",
        "clear_annotations": "fits",
        "export_annotations": "fits",
        "list_fits_bookmarks": "fits",
        "save_fits_bookmark": "fits",
        "delete_fits_bookmark": "fits",
        // FITS viewer parity (UI parity)
        "select_hdu": "fits",
        "fits_auto_cut": "fits",
        "start_blink": "fits",
        "set_blink": "fits",
        "stop_blink": "fits",
        "blink_fits_tabs": "fits",
        "switch_fits_tab": "fits",
        "set_tab_sync": "fits",
        "search_at_crosshair": "fits",
        "export_fits_figure": "fits",
        // Spec Viewer
        "open_spectrum": "spectra",
        "get_spec_view": "spectra",
        "get_spec_image": "spectra",
        "set_spec_view": "spectra",
        "get_spectrum": "spectra",
        "close_spectrum": "spectra",
        "set_spectrum_facts": "spectra",
        "annotate_spectrum": "spectra",
        "list_spectrum_annotations": "spectra",
        "export_spectrum": "spectra",
        "list_line_lists": "spectra",
        "find_spectrum_files": "spectra",
        // Remote Analysis (plan 69 D3): its screen's twins, its projects, the analyses and their environment
        "get_analysis_view": "analysis",
        "set_analysis_view": "analysis",
        "get_analysis_image": "analysis",
        "set_analysis_source_facts": "analysis",
        "get_analysis_spectrum": "analysis",
        "annotate_analysis_spectrum": "analysis",
        "list_analysis_spectrum_annotations": "analysis",
        "export_analysis_spectrum": "analysis",
        "list_projects": "analysis",
        "get_compute_env": "analysis",
        "verify_compute_env": "analysis",
        "suggest_analysis_images": "analysis",
        "list_analyses": "analysis",
        "check_analysis": "analysis",
        "set_analysis_form": "analysis",
        "list_analysis_runs": "analysis",
        "get_analysis_run": "analysis",
        "get_analysis_code": "analysis",
        "export_analysis_run": "analysis",
        "export_analysis_table": "analysis",
        "delete_analysis_run": "analysis",
        "get_analysis_package": "analysis",
        "remove_analysis_package": "analysis",
        "create_project": "analysis",
        "copy_project_to_storage": "analysis",
        "remove_project_from_mac": "analysis",
        "open_project": "analysis",
        "close_project": "analysis",
        "update_project": "analysis",
        "add_to_project": "analysis",
        "remove_from_project": "analysis",
        "delete_project": "analysis",
        // Cube Viewer
        "open_cube": "cube",
        "get_cube_view": "cube",
        "get_cube_image": "cube",
        "annotate_cube": "cube",
        "list_cube_annotations": "cube",
        "set_cube_view": "cube",
        "set_cube_camera": "cube",
        "probe_cube_spectrum": "cube",
        "list_recent_fits": "fits",
        "list_recent_cubes": "cube",
        "show_cube_spectrum": "cube",
        "get_cube_channel_profile": "cube",
        "set_cube_transfer": "cube",
        "switch_cube_tab": "cube",
        "export_cube_figure": "cube",
        // Storage (VOSpace)
        "list_vospace_path": "storage",
        "show_storage_folder": "storage",
        "list_storage_kinds": "storage",
        "sync_storage": "storage",
        "list_sync_conflicts": "storage",
        "resolve_sync_conflict": "storage",
        "get_vospace_node": "storage",
        "read_vospace_file": "storage",
        "upload_to_vospace": "storage",
        "upload_text_to_vospace": "storage",
        "download_vospace_file": "storage",
        "download_from_vospace": "storage",
        "create_vospace_folder": "storage",
        "vospace_mkdir": "storage",
        "delete_vospace_node": "storage",
        "clear_user_site": "storage",
        "get_storage_quota": "storage",
        "upload_file_to_vospace": "storage",
        "set_vospace_acl": "storage",
        "open_vospace_file": "storage",
        // Sessions
        "list_sessions": "sessions",
        "get_session": "sessions",
        "list_session_types": "sessions",
        "list_session_images": "sessions",
        "list_recent_launches": "sessions",
        "remove_recent_launch": "sessions",
        "clear_recent_launches": "sessions",
        "clear_image_cache": "sessions",
        "launch_session": "sessions",
        "renew_session": "sessions",
        "delete_session": "sessions",
        "delete_sessions_bulk": "sessions",
        "get_platform_load": "sessions",
        // Sessions parity (UI parity)
        "get_session_events": "sessions",
        "get_session_logs": "sessions",
        "open_session": "sessions",
        // Headless / Batch
        "list_headless_jobs": "headless",
        "get_headless_job": "headless",
        "get_headless_job_logs": "headless",
        "get_headless_job_events": "headless",
        "launch_headless_job": "headless",
        "list_job_history": "headless",
        // Image Discovery
        "find_images_with_packages": "discovery",
        "discover_image_packages": "discovery",
        "list_probe_failures": "discovery",
        "get_probe_logs": "discovery",
        "get_image_manifest": "discovery",
        "clear_probe_failures": "discovery",
        "clear_image_manifests": "discovery",
        "search_packages": "discovery",
        "describe_image": "discovery",
        "search_image_registry": "discovery",
        "list_my_images": "discovery",
        "add_registry_image": "discovery",
        "remove_registry_image": "discovery",
        // AI Compute
        "run_code": "compute",
        "run_code_output": "compute",
        "start_compute": "compute",
        "stop_compute": "compute",
        "get_compute_state": "compute",
        "list_compute_runs": "compute",
        "get_compute_view": "compute",
        "show_compute_run": "compute",
        "set_compute_snippet": "compute",
        // View & Navigation
        "set_search_focus": "navigation",
        "navigate_to": "navigation",
        "list_open_tabs": "navigation",
        "close_active_tab": "navigation",
        "close_tab": "navigation",
        "list_local_folder": "navigation",
        "open_local_file": "navigation",
        "request_folder_access": "navigation",
        // Settings reads
        "get_endpoints": "foundational",
        "get_compute_config": "compute",
        // Agent Control
        "list_guide_tools": "control",
        "set_tool_description": "control",
        "clear_tool_description": "control",
        "add_guide_tool": "control",
        "update_guide_tool": "control",
        "delete_guide_tool": "control",
        "list_pending_proposals": "control",
        "get_proposal_state": "control",
        "withdraw_proposal": "control",
        "start_background_apply": "control",
        "get_job_status": "control",
        "list_events": "control",
        // Workflows
        "list_workflows": "workflows",
        "get_workflow": "workflows",
        "save_workflow": "workflows",
        "update_workflow": "workflows",
        "set_workflow_step": "workflows",
        "use_workflow": "workflows",
        "delete_workflow": "workflows",
        // Session log (plan 23), and the session itself (plan 25)
        "start_session": "sessionLog",
        "get_session_log": "sessionLog",
        "explain_log_entry": "sessionLog",
        "list_session_logs": "sessionLog",
        "export_session_log": "sessionLog",
        "delete_session_logs": "sessionLog",
    ]

    /// Each analysis's tool, from the catalogue: generated, like the tool.
    private static let analysisTools: [String: String] = Dictionary(
        uniqueKeysWithValues: AnalysisCatalog.standard.all.map { ($0.id, "analysis") })

    /// Category id for a tool name, defaulting to ``guides``.
    static func categoryID(forTool name: String) -> String {
        categoryByTool[name] ?? analysisTools[name] ?? guides.id
    }

    /// Every explicitly-mapped tool name — the parity guardrail test
    /// cross-checks this against the live registry in both directions.
    static var allMappedToolNames: [String] { Array(categoryByTool.keys) + Array(analysisTools.keys) }
}

/// AI Guide user preferences stored in `UserDefaults`. Defined here so the
/// landing tile and the Settings ▸ MCP toggle share one key (no drift).
enum AIGuidePreferences {
    /// Whether the AI Guide tile shows on the landing launchpad. OFF by default —
    /// the tile is hidden until the user enables it in Settings ▸ MCP Clients.
    /// Showing/hiding it only toggles the launchpad shortcut — saved description
    /// overrides and guide tools stay active in the MCP server regardless.
    static let showLandingTileKey = "verbinal.aiGuide.showLandingTile"

    /// The AI Guide screen's Tiles / See Everything choice.
    static let viewModeKey = "aiGuide.viewMode"
}
