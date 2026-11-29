--[[

FindNonLiteralTabLinesTest.spec

Exercises literal-only tab exemptions, interpolation code, lexical failures, and stable
line reporting without changing the inspected text. Placeholders keep fixture tabs out of
this test's own source indentation.

--]]

const Testable = require("@devpackages/Testable")
const expect, it = Testable.expect, Testable.it

const FindNonLiteralTabLines = require("../Scripts/Helpers/FindNonLiteralTabLines.func")
const luau = require("@lune/luau")

const CASES = {
    { Name = "empty input", Source = "", Expected = "" },
    { Name = "space-only code", Source = "return 1", Expected = "" },
    { Name = "shebang without newline", Source = '#!shell "<TAB>"', Expected = "1" },
    { Name = "NUL in shebang without newline", Source = '#!shell\0 "<TAB>"', Expected = "1" },
    { Name = "single quoted payload", Source = "return 'a<TAB>b'", Expected = "" },
    { Name = "double quoted payload", Source = 'return "a<TAB>b"', Expected = "" },
    { Name = "backtick payload", Source = "return `a<TAB>b`", Expected = "" },
    { Name = "empty literals and escaped tab text", Source = [=[return {'', "", ``, "\t"}]=], Expected = "" },
    { Name = "quoted lexical markers", Source = [==[return "-- [[ ` { <TAB> } ]=]" ]==], Expected = "" },
    { Name = "escaped quotes", Source = [=[return {'a\'<TAB>b', "c\"<TAB>d"}]=], Expected = "" },
    { Name = "escaped backslashes", Source = [=[return "a\\<TAB>b"]=], Expected = "" },
    { Name = "escaped backticks and braces", Source = [=[return `a\`<TAB>\{b}`]=], Expected = "" },
    { Name = "escaped raw tab", Source = [=[return "a\<TAB>b"]=], Expected = "" },
    { Name = "ordinary Luau escape", Source = [=[return "\q<TAB>b"]=], Expected = "" },
    { Name = "hex and decimal escapes", Source = [=[return "\x41<TAB>\255<TAB>\1b"]=], Expected = "" },
    { Name = "Unicode braces in backtick text", Source = [=[return `\u{1F600}<TAB>\u{7B}`]=], Expected = "" },
    { Name = "code before and after literals", Source = '<TAB>return "a<TAB>b"<TAB>', Expected = "1" },
    { Name = "tabs between tokens", Source = 'const<TAB>x = "payload<TAB>"', Expected = "1" },
    { Name = "line comment with fake literal", Source = '-- "<TAB>" [[<TAB>]]', Expected = "1" },
    { Name = "long comment", Source = '--[==[\n"<TAB>"\n]==]\n<TAB>return 1', Expected = "2,4" },
    { Name = "comment delimiter counts", Source = '--[=[<TAB>]]\n<TAB>]=]\nreturn "<TAB>"', Expected = "1,2" },
    {
        Name = "malformed comment opener stays a line comment",
        Source = '--[=x "<TAB>"\nreturn "<TAB>"',
        Expected = "1"
    },
    { Name = "long bracket content", Source = "return [[\n<TAB>payload\n]]", Expected = "" },
    { Name = "long bracket exact equals", Source = 'return [==[<TAB>]] ]=] " ` {<TAB>}]==]', Expected = "" },
    { Name = "opening delimiter indentation", Source = "return\n<TAB>[[payload<TAB>]]", Expected = "2" },
    { Name = "closing delimiter indentation", Source = "return [[\n<TAB>payload\n<TAB>]]", Expected = "3" },
    { Name = "tabs after closing delimiter", Source = "return [[<TAB>payload]]<TAB>", Expected = "1" },
    { Name = "closing line payload", Source = "return [[\n<TAB>payload]]", Expected = "" },
    { Name = "LF escaped newline", Source = 'return "a\\\n<TAB>b"', Expected = "" },
    { Name = "CRLF escaped newline", Source = 'return "a\\\r\n<TAB>b"', Expected = "" },
    { Name = "backtick escaped newline", Source = "return `a\\\r\n<TAB>b`", Expected = "" },
    { Name = "quoted z whitespace", Source = 'return "a\\z<TAB>\r\n<TAB>b<TAB>"', Expected = "1,2" },
    { Name = "backtick z whitespace", Source = "return `a\\z<TAB>\n<TAB>b<TAB>`", Expected = "1,2" },
    { Name = "escaped slash before z", Source = [=[return "a\\z<TAB>b"]=], Expected = "" },
    { Name = "interpolation expression tab", Source = "return `a<TAB>{<TAB>value}<TAB>b`", Expected = "1" },
    { Name = "string inside expression", Source = [=[return `a<TAB>{"b<TAB>"}<TAB>c`]=], Expected = "" },
    { Name = "long string inside expression", Source = "return `a{[[\n<TAB>b\n]]}<TAB>c`", Expected = "" },
    {
        Name = "nested braces and quoted braces",
        Source = [=[return `a{({Value = "}<TAB>"}).Value}<TAB>b`]=],
        Expected = ""
    },
    { Name = "nested interpolated strings", Source = [=[return `a{`b<TAB>{"c<TAB>"}`}<TAB>d`]=], Expected = "" },
    { Name = "nested expression code", Source = "return `a{`b{\n<TAB>value}`}`", Expected = "2" },
    { Name = "line comment inside expression", Source = "return `a{value -- `<TAB>}\n}<TAB>b`", Expected = "1" },
    { Name = "long comment inside expression", Source = "return `a{value --[=[<TAB>}`]=]\n}<TAB>b`", Expected = "1" },
    { Name = "unique sorted lines at EOF", Source = '<TAB><TAB>return "<TAB>"\r\n\n<TAB><TAB>', Expected = "1,3" },
    { Name = "unclosed quoted string", Source = 'return "<TAB>\n<TAB>return "<TAB>"', Expected = "1,2" },
    { Name = "unclosed single quoted string", Source = "return '<TAB>", Expected = "1" },
    { Name = "unclosed long string", Source = 'return [=[\n<TAB>payload\n<TAB>return "<TAB>"', Expected = "2,3" },
    { Name = "mismatched long closer", Source = "return [==[<TAB>\n]=]\n<TAB>return 1", Expected = "1,3" },
    { Name = "unclosed long comment", Source = '--[=[<TAB>\n<TAB>return "<TAB>"', Expected = "1,2" },
    { Name = "malformed long opener", Source = '[=x "<TAB>"\n<TAB>return 1', Expected = "1,2" },
    { Name = "unclosed backtick", Source = 'return `a<TAB>{"<TAB>"}', Expected = "1" },
    { Name = "unfinished interpolation", Source = 'return `a<TAB>{"<TAB>"\n<TAB>value', Expected = "1,2" },
    { Name = "unfinished nested string", Source = 'return `a<TAB>{"<TAB>', Expected = "1" },
    { Name = "unescaped backtick newline", Source = "return `a<TAB>\n<TAB>code`", Expected = "1,2" },
    { Name = "unescaped CR", Source = 'return "a<TAB>\r<TAB>code"', Expected = "1,2" },
    { Name = "double interpolation brace", Source = 'return `a<TAB>{{"<TAB>"}}`', Expected = "1" },
    { Name = "trailing backslash", Source = 'return "a<TAB>\\', Expected = "1" },
    { Name = "short hex escape", Source = [=[return "a<TAB>\x1"; return "<TAB>"]=], Expected = "1" },
    { Name = "invalid hex escape", Source = [=[return "a<TAB>\xGG"]=], Expected = "1" },
    { Name = "oversized decimal escape", Source = [=[return "a<TAB>\256"]=], Expected = "1" },
    { Name = "empty Unicode escape", Source = [=[return `a<TAB>\u{}`]=], Expected = "1" },
    { Name = "unclosed Unicode escape", Source = [=[return `a<TAB>\u{41`]=], Expected = "1" },
    { Name = "oversized Unicode escape", Source = [=[return "a<TAB>\u{110000}"]=], Expected = "1" },
    { Name = "missing Unicode braces", Source = [=[return "a<TAB>\u41"]=], Expected = "1" },
    { Name = "NUL in code", Source = '\0 return "<TAB>"', Expected = "1" },
    { Name = "NUL in string", Source = 'return "a<TAB>\0b"', Expected = "1" },
    { Name = "NUL in long string", Source = "return [[a<TAB>\0b]]", Expected = "1" },
    { Name = "NUL in line comment", Source = '--\0\nreturn "<TAB>"', Expected = "2" },
    { Name = "previous valid literal before failure", Source = 'const a = "<TAB>"\nreturn "<TAB>', Expected = "2" },
    { Name = "even slash run closes quote", Source = [=[const a = "\\"<TAB>; return "<TAB>"]=], Expected = "1" },
    { Name = "even slash run closes backtick", Source = [=[const a = `\\`<TAB>; return `<TAB>`]=], Expected = "1" },
    { Name = "CR-only line comment terminator", Source = '-- comment\rreturn "<TAB>payload"', Expected = "" },
    { Name = "CR-only closing indentation", Source = "return [[\r<TAB>payload\r<TAB>]]", Expected = "3" },
    { Name = "CR-only payload", Source = "return [=[\r<TAB>payload\r]=]", Expected = "" },
    { Name = "CR-only escaped newline", Source = 'return "a\\\r<TAB>b"', Expected = "" },
    { Name = "mixed newline reporting", Source = "<TAB>\r<TAB>\r\n<TAB>\n<TAB>", Expected = "1,2,3,4" },
    { Name = "long CRLF payload", Source = "return [==[\r\n<TAB>payload\r\n]==]", Expected = "" },
    { Name = "long CRLF closing indentation", Source = "return [==[\r\n<TAB>payload\r\n<TAB>]==]", Expected = "3" },
    { Name = "Unicode payload before tab", Source = 'return "雪<TAB>café"', Expected = "" },
    { Name = "comments after valid literals", Source = 'return "<TAB>" --[=[\n<TAB>comment\n]=]', Expected = "2" }
}

return function()
    for _, case in CASES do
        it(`should classify {case.Name}`, function()
            const source = string.gsub(case.Source, "<TAB>", "\t")
            expect(table.concat(FindNonLiteralTabLines(source), ",")).to.equal(case.Expected)
            expect(table.concat(FindNonLiteralTabLines(source), ",")).to.equal(case.Expected)
            if case.Expected == "" then
                expect(#luau.compile(source) > 0).to.equal(true)
                const normalized = string.gsub(string.gsub(source, "\r\n", "\n"), "\r", "\n")
                const _, newlines = string.gsub(normalized, "\n", "")
                const surrounded = `\t\n{source}\n\t`
                expect(table.concat(FindNonLiteralTabLines(surrounded), ",")).to.equal(`1,{newlines + 3}`)
            end
        end)
    end

    for _, newline in
        { { Name = "LF", Value = "\n" }, { Name = "CR", Value = "\r" }, { Name = "CRLF", Value = "\r\n" } }
    do
        const cases = {
            { Source = '#!shell "<TAB>"', Expected = "1" },
            { Source = "#!shell '<TAB>'", Expected = "1" },
            { Source = "#!shell `<TAB>`", Expected = "1" },
            { Source = "#!shell [=[<TAB>]=]", Expected = "1" },
            { Source = '#!shell "', Expected = "" },
            { Source = "#!shell '", Expected = "" },
            { Source = "#!shell `", Expected = "" },
            { Source = "#!shell [=[", Expected = "" },
            { Source = '#!shell <TAB>"', Expected = "1" },
            { Source = ' #!shell "', Expected = "2" },
            { Source = `<NL>#!shell "`, Expected = "3" },
            { Source = '#!shell\0 "<TAB>"', Expected = "1,2" },
            { Source = "#!shell<NL>\0", Expected = "3" }
        }
        for index, case in cases do
            it(`should classify shebang case {index} with {newline.Name}`, function()
                const source = string.gsub(
                    string.gsub(`{case.Source}<NL>return "<TAB>payload"`, "<NL>", newline.Value),
                    "<TAB>",
                    "\t"
                )
                expect(table.concat(FindNonLiteralTabLines(source), ",")).to.equal(case.Expected)
                expect(table.concat(FindNonLiteralTabLines(source), ",")).to.equal(case.Expected)
                if case.Expected == "" then
                    -- The compile API takes Luau code, without the runner's shebang.
                    const body = string.sub(source, (string.find(source, "[\r\n]") :: number) + #newline.Value)
                    expect(#luau.compile(body) > 0).to.equal(true)
                end
            end)
        end
    end

    it("should reject non-string input", function()
        expect(function()
            FindNonLiteralTabLines(nil :: any)
        end).to.throw()
    end)
end
