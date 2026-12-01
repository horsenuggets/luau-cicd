--[[

CheckJsonFormatTest.spec

Verifies JSON discovery, opt-in cache arguments, and formatter result handling at the
Prettier process boundary. Native Prettier owns cache contents and invalidation.

--]]

const Testable = require("@devpackages/Testable")
const afterEach, beforeEach, expect, it = Testable.afterEach, Testable.beforeEach, Testable.expect, Testable.it

const TestEnvironment = require("./Helpers/TestEnvironment")
const process = require("@lune/process")

return function()
    local env: TestEnvironment.Environment

    beforeEach(function()
        env = TestEnvironment.create()
        env.WriteFile(
            "bin/prettier",
            [[#!/bin/sh
if [ "$1" = "--version" ]; then exit 0; fi
printf '%s\n' "$@" > "$CALL_LOG"
printf 'formatter output\n'
printf 'formatter diagnostics\n' >&2
exit "${FORMATTER_EXIT:-0}"
]]
        )
        const result = process.exec("chmod", { "+x", `{env.Path}/bin/prettier` })
        assert(result.ok, result.stderr)
    end)

    afterEach(function()
        env.Cleanup()
    end)

    const function run(args: { string }?, exitCode: string?): TestEnvironment.ExecResult
        assert(args == nil or type(args) == "table", "Expected optional arguments.")
        assert(exitCode == nil or type(exitCode) == "string", "Expected an optional exit code.")

        return env.RunScript("CheckJsonFormat", args, {
            CALL_LOG = `{env.Path}/calls.txt`,
            FORMATTER_EXIT = exitCode or "0",
            PATH = `{env.Path}/bin:{process.env.PATH}`
        })
    end

    it("should preserve uncached arguments and sorted discovery with exclusions", function()
        env.WriteFile("z.json", "{}\n")
        env.WriteFile("Source/Build/a.json", "{}\n")
        env.WriteFile("Source/not-json.txt", "ignored")
        env.WriteFile("Source/Packages/ignored.json", "ignored")
        env.WriteFile("Submodules/ignored.json", "ignored")
        env.WriteFile(".wt/ignored.json", "ignored")
        env.WriteFile("Build/ignored.json", "ignored")

        const result = run()
        expect(result.code).to.equal(0)
        expect(result.stdout).to.contain("Found 2 JSON files to check.")
        expect(env.ReadFile("calls.txt")).to.equal("--check\n--tab-width\n4\n./Source/Build/a.json\n./z.json\n")
    end)

    it("should opt into the native content cache and preserve a path containing spaces", function()
        env.WriteFile("file.json", "{}\n")

        const result = run({ "--cache-location", "cache folder/prettier-cache" })
        expect(result.code).to.equal(0)
        expect(result.stdout).to.contain("JSON formatting check passed.")
        expect(env.ReadFile("calls.txt")).to.equal(
            "--check\n--tab-width\n4\n--cache\n--cache-strategy\ncontent\n--cache-location\ncache folder/prettier-cache\n./file.json\n"
        )
    end)

    it("should preserve diagnostics and map formatter failures to exit one in both modes", function()
        env.WriteFile("file.json", "{}\n")
        for _, args in { {}, { "--cache-location", "cache/prettier-cache" } } do
            const result = run(args, "2")
            expect(result.code).to.equal(1)
            expect(result.stdout).to.contain("JSON formatting check failed.")
            expect(result.stdout).to.contain("formatter output")
            expect(result.stdout).to.contain("formatter diagnostics")
        end
    end)

    it("should reject malformed arguments before invoking the formatter", function()
        for _, args in
            {
                { "--cache-location" },
                { "--cache-location", "" },
                { "--cache-location", "--check" },
                { "--other", "cache" },
                { "--cache-location", "cache", "extra" }
            }
        do
            const result = run(args)
            expect(result.code).to.equal(1)
            expect(result.stdout).to.contain("[Usage] CheckJsonFormat.exec.luau [--cache-location <path>]")
            expect(env.FileExists("calls.txt")).to.equal(false)
        end
    end)

    it("should succeed without a formatter check when no JSON files exist", function()
        const result = run({ "--cache-location", "cache/prettier-cache" })
        expect(result.code).to.equal(0)
        expect(result.stdout).to.contain("No JSON files found to check.")
        expect(env.FileExists("calls.txt")).to.equal(false)
    end)
end
