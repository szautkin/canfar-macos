// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Scans notebook cells for Python import statements and identifies missing packages.
enum DependencyScanner {

    /// Known standard library modules (not installable via pip).
    private static let stdlib: Set<String> = [
        "abc", "aifc", "annotationlib", "antigravity", "argparse", "array", "ast",
        "asynchat", "asyncio", "asyncore", "atexit", "audioop", "base64", "bdb",
        "binascii", "binhex", "bisect", "builtins", "bz2", "cProfile", "calendar",
        "cgi", "cgitb", "chunk", "cmath", "cmd", "code", "codecs", "codeop",
        "collections", "colorsys", "compileall", "compression", "concurrent",
        "configparser", "contextlib", "contextvars", "copy", "copyreg", "crypt",
        "csv", "ctypes", "curses", "dataclasses", "datetime", "dbm", "decimal",
        "difflib", "dis", "distutils", "doctest", "email", "encodings", "ensurepip",
        "enum", "errno", "faulthandler", "fcntl", "filecmp", "fileinput", "fnmatch",
        "formatter", "fractions", "ftplib", "functools", "gc", "genericpath",
        "getopt", "getpass", "gettext", "glob", "graphlib", "grp", "gzip",
        "hashlib", "heapq", "hmac", "html", "http", "idlelib", "imaplib", "imghdr",
        "imp", "importlib", "inspect", "io", "ipaddress", "itertools", "json",
        "keyword", "lib2to3", "linecache", "locale", "logging", "lzma", "mailbox",
        "mailcap", "marshal", "math", "mimetypes", "mmap", "modulefinder", "msilib",
        "msvcrt", "multiprocessing", "netrc", "nis", "nntplib", "nt", "ntpath",
        "nturl2path", "numbers", "opcode", "operator", "optparse", "os",
        "ossaudiodev", "parser", "pathlib", "pdb", "pickle", "pickletools", "pipes",
        "pkgutil", "platform", "plistlib", "poplib", "posix", "posixpath", "pprint",
        "profile", "profiling", "pstats", "pty", "pwd", "py_compile", "pyclbr",
        "pydoc", "pydoc_data", "pyexpat", "queue", "quopri", "random", "re",
        "readline", "reprlib", "resource", "rlcompleter", "runpy", "sched",
        "secrets", "select", "selectors", "shelve", "shlex", "shutil", "signal",
        "site", "smtpd", "smtplib", "sndhdr", "socket", "socketserver", "spwd",
        "sqlite3", "ssl", "stat", "statistics", "string", "stringprep", "struct",
        "subprocess", "sunau", "symbol", "symtable", "sys", "sysconfig", "syslog",
        "tabnanny", "tarfile", "telnetlib", "tempfile", "termios", "textwrap",
        "this", "threading", "time", "timeit", "tkinter", "token", "tokenize",
        "tomllib", "trace", "traceback", "tracemalloc", "tty", "turtle",
        "turtledemo", "types", "typing", "unicodedata", "unittest", "urllib", "uu",
        "uuid", "venv", "warnings", "wave", "weakref", "webbrowser", "winreg",
        "winsound", "wsgiref", "xdrlib", "xml", "xmlrpc", "zipapp", "zipfile",
        "zipimport", "zlib", "zoneinfo",
    ]

    /// Known module name → pip package name mappings.
    private static let packageMap: [String: String] = [
        "PIL": "Pillow",
        "cv2": "opencv-python",
        "sklearn": "scikit-learn",
        "skimage": "scikit-image",
        "yaml": "PyYAML",
        "bs4": "beautifulsoup4",
        "dateutil": "python-dateutil",
        "attr": "attrs",
        "serial": "pyserial",
        "usb": "pyusb",
        "gi": "PyGObject",
        "wx": "wxPython",
    ]

    /// Extract top-level module names from import statements in source code.
    static func extractImports(from sources: [String]) -> Set<String> {
        var modules: Set<String> = []

        func insert(_ dotted: Substring) {
            // A relative import starts with a dot, so its first part is empty.
            let module = String(dotted.split(separator: ".", omittingEmptySubsequences: false).first ?? "")
            // Only a Python identifier is offered to pip.
            if module.range(of: #"\A[A-Za-z_][A-Za-z0-9_]*\z"#, options: .regularExpression) != nil {
                modules.insert(module)
            }
        }

        for source in sources {
            let code = withoutLiterals(source)
                .replacingOccurrences(of: "\\\r\n", with: " ")
                .replacingOccurrences(of: "\\\n", with: " ")
            for statement in code.split(whereSeparator: { $0.isNewline || $0 == ";" }) {
                let trimmed = statement.drop(while: \.isWhitespace)
                let words = trimmed.split(maxSplits: 2, whereSeparator: \.isWhitespace)
                guard words.count > 1 else { continue }

                if words[0] == "import" {
                    // import X as Y, Z
                    for part in trimmed.dropFirst(words[0].count).split(separator: ",") {
                        if let name = part.split(whereSeparator: \.isWhitespace).first { insert(name) }
                    }
                } else if words[0] == "from" {
                    insert(words[1])
                }
            }
        }

        return modules
    }

    /// The code with its comments removed and its strings emptied: an "import"
    /// written in a docstring imports nothing.
    private static func withoutLiterals(_ source: String) -> String {
        let code = NSMutableString(string: source)
        for token in PythonHighlighter.literalTokens(in: source).reversed() {
            code.replaceCharacters(in: token.range, with: token.kind == .comment ? "" : "\"\"")
        }
        return code as String
    }

    /// Filter to only third-party packages (not in stdlib).
    static func thirdPartyModules(from modules: Set<String>) -> [String] {
        modules.filter { !stdlib.contains($0) && !$0.hasPrefix("_") }
            .sorted()
    }

    /// Map module name to pip package name.
    static func pipPackageName(for module: String) -> String {
        packageMap[module] ?? module
    }

    /// A distribution name as PEP 503 compares it: "Typing_Extensions" is "typing-extensions".
    static func normalized(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "[-_.]+", with: "-", options: .regularExpression)
    }

    private struct InstalledPackage: Decodable {
        let name: String
    }

    /// The installed packages, by normalized name; `nil` when pip could not say.
    static func installedPackages(pythonPath: String) -> Set<String>? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pythonPath)
        process.arguments = ["-m", "pip", "list", "--format=json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }
        // Read before waiting: a long list fills the pipe, and pip then waits to be read.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let packages = try? JSONDecoder().decode([InstalledPackage].self, from: data) else { return nil }
        return Set(packages.map { normalized($0.name) })
    }

    /// The pip packages the code imports from outside the standard library.
    static func requiredPackages(in sources: [String]) -> [String] {
        thirdPartyModules(from: extractImports(from: sources)).map { pipPackageName(for: $0) }
    }

    /// Find missing packages for a notebook's code cells. Nothing is offered
    /// when the installed packages cannot be listed.
    static func findMissing(sources: [String], pythonPath: String) -> [String] {
        let required = requiredPackages(in: sources)
        guard !required.isEmpty, let installed = installedPackages(pythonPath: pythonPath) else { return [] }
        return required.filter { !installed.contains(normalized($0)) }
    }
}
