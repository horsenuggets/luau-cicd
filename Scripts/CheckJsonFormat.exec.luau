#!/usr/bin/env -S lune run

--[[

CheckJsonFormat.exec

Validates that all JSON files are formatted according to project standards using Prettier.
Ensures consistent 4-space indentation as specified in .editorconfig.
Optionally uses Prettier's native content cache at the supplied location.

[Usage] ./Scripts/CheckJsonFormat.exec.luau [--cache-location <path>]

--]]

const IsExcludedPath = require("./Helpers/IsExcludedPath.func")
const fs = require("@lune/fs")
const process = require("@lune/process")
const MAX_ARGUMENT_BYTES = 16 * 1024

const function findJsonFiles(dir: string): { string }
    assert(type(dir) == "string", "Expected a string for the directory.")

    const files: { string } = {}

    const function traverse(currentDir: string)
        assert(type(currentDir) == "string", "Expected a string for the directory.")

        const entries = fs.readDir(currentDir)

        for _, entry in entries do
            const path = `{currentDir}/{entry}`

            -- Skip root-only folders because this check always scans the repository root.
            if IsExcludedPath(path, true) then
                continue
            end

            if fs.isDir(path) then
                traverse(path)
            elseif fs.isFile(path) and string.match(entry, "%.json$") then
                table.insert(files, path)
            end
        end
    end

    traverse(dir)
    table.sort(files)
    return files
end

const function checkPrettierInstalled(): boolean
    const result = process.exec("prettier", { "--version" })
    return result.ok
end

const CheckJsonFormat = {}

function CheckJsonFormat.exec()
    const cliArgs = process.args
    if
        #cliArgs ~= 0
        and (
            #cliArgs ~= 2
            or cliArgs[1] ~= "--cache-location"
            or cliArgs[2] == ""
            or string.sub(cliArgs[2], 1, 2) == "--"
        )
    then
        print("[Usage] CheckJsonFormat.exec.luau [--cache-location <path>]")
        process.exit(1)
    end

    print("Checking JSON formatting...")

    if not checkPrettierInstalled() then
        print('Prettier is not installed. Install it with "npm install -g prettier".')
        process.exit(1)
    end

    const jsonFiles = findJsonFiles(".")

    if #jsonFiles == 0 then
        print("No JSON files found to check.")
        return
    end

    print(`Found {#jsonFiles} JSON {if #jsonFiles == 1 then "file" else "files"} to check.`)

    -- Build Prettier arguments with the required indentation width.
    const args = { "--check", "--tab-width", "4" }
    if #cliArgs == 2 then
        table.insert(args, "--cache")
        table.insert(args, "--cache-strategy")
        table.insert(args, "content")
        table.insert(args, "--cache-location")
        table.insert(args, cliArgs[2])
    end
    local fixedBytes = 0
    for _, argument in args do
        fixedBytes += #argument + 1
    end

    const function checkBatch(arguments: { string }): boolean
        assert(type(arguments) == "table", "Expected formatter arguments.")
        const started, result = pcall(process.exec, "prettier", arguments)
        if not started then
            print(`Could not run Prettier. {tostring(result)}`)
            return false
        end
        if not result.ok then
            if result.stdout ~= "" then
                print(result.stdout)
            end
            if result.stderr ~= "" then
                print(result.stderr)
            end
        end
        return result.ok
    end

    -- Leave room for environment, argument pointers and platform command encoding.
    local batch = table.clone(args)
    local bytes = fixedBytes
    local passed = true
    for _, file in jsonFiles do
        const fileBytes = #file + 1
        if fixedBytes + fileBytes > MAX_ARGUMENT_BYTES then
            print(`Formatter arguments for "{file}" exceed the command size limit.`)
            process.exit(1)
        end
        if bytes + fileBytes > MAX_ARGUMENT_BYTES then
            if not checkBatch(batch) then
                passed = false
            end
            batch = table.clone(args)
            bytes = fixedBytes
        end
        table.insert(batch, file)
        bytes += fileBytes
    end
    if not checkBatch(batch) then
        passed = false
    end

    if passed then
        print("JSON formatting check passed.")
        process.exit(0)
    end
    print("JSON formatting check failed.")
    print('Run "prettier --write --tab-width 4 <file>" to fix formatting.')
    process.exit(1)
end

CheckJsonFormat.exec()
