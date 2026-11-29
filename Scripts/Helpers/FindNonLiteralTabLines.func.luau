--[[

FindNonLiteralTabLines.func

Returns sorted, unique line numbers containing tabs outside validated string content.
Scans text without rewriting it. Literal exemptions are provisional until the enclosing
strings close; malformed or unfinished constructs fail closed for the remaining text.

--]]

const SPECIAL = "[%-\"'`%[{}%z]"

type Frame = {
    Depth: number,
    Kind: "Code" | "String",
    Quote: string,
    TabStart: number
}

-- Luau accepts ordinary escaped characters verbatim, as well as decimal, hexadecimal,
-- Unicode, newline, and whitespace-skipping escapes. Return the next byte or nil on error.
const function escapeEnd(text: string, index: number): number?
    const escaped = string.sub(text, index + 1, index + 1)
    local cursor = index + 2
    if escaped == "" or escaped == "\0" then
        return nil
    elseif escaped == "z" then
        const _, finish = string.find(text, "^%s*", cursor)
        return (finish :: number) + 1
    elseif escaped == "\r" then
        return if string.sub(text, cursor, cursor) == "\n" then cursor + 1 else cursor
    elseif escaped == "x" then
        const digits = string.sub(text, cursor, cursor + 1)
        return if #digits == 2 and string.match(digits, "^%x%x$") then cursor + 2 else nil
    elseif escaped == "u" then
        const digits = string.match(text, "^{(%x+)}", cursor)
        if digits == nil or #digits > 16 or (tonumber(digits, 16) :: number) > 0x10FFFF then
            return nil
        end
        return cursor + #digits + 2
    elseif string.match(escaped, "%d") then
        const digits = string.match(text, "^%d%d?%d?", index + 1) :: string
        return if (tonumber(digits) :: number) <= 255 then index + 1 + #digits else nil
    end
    return cursor
end

const function findNonLiteralTabLines(text: string): { number }
    assert(type(text) == "string", "Expected a string for the file content.")

    const literalTabs: { number } = {}
    const nul = string.find(text, "\0", 1, true)
    const stack: { Frame } = { { Depth = 0, Kind = "Code", Quote = "", TabStart = 0 } }
    local cursor = 1

    -- A leading shebang is shell text, not Luau literals. Still report its tabs below,
    -- and do not recognize later literals if a NUL interrupts it before the newline.
    if string.sub(text, 1, 2) == "#!" then
        cursor = string.find(text, "[\r\n]") or #text + 1
        if nul ~= nil and nul < cursor then
            cursor = #text + 1
        end
    end

    const function allowTabs(first: number, last: number)
        for index = first, last do
            if string.byte(text, index) == 9 then
                table.insert(literalTabs, index)
            end
        end
    end

    -- A whitespace-only prefix on a closing delimiter's line is delimiter indentation,
    -- not an exemption for tab-indented source. Other payload whitespace stays untouched.
    const function closeString(index: number)
        local prefix = index - 1
        while prefix > 0 and string.match(string.sub(text, prefix, prefix), "[ \t]") do
            prefix -= 1
        end
        if prefix > 0 and string.match(string.sub(text, prefix, prefix), "[\r\n]") then
            while #literalTabs > 0 and literalTabs[#literalTabs] > prefix do
                table.remove(literalTabs)
            end
        end
    end

    while cursor <= #text do
        const frame = stack[#stack]
        const char = string.sub(text, cursor, cursor)
        if frame.Kind == "String" then
            if char == frame.Quote then
                closeString(cursor)
                table.remove(stack)
                cursor += 1
            elseif char == "\n" or char == "\r" or char == "\0" then
                break
            elseif char == "\\" then
                const finish = escapeEnd(text, cursor)
                if finish == nil then
                    break
                end
                if string.sub(text, cursor + 1, cursor + 1) ~= "z" then
                    allowTabs(cursor, finish - 1)
                end
                cursor = finish
            elseif char == "{" and frame.Quote == "`" then
                if string.sub(text, cursor + 1, cursor + 1) == "{" then
                    break
                end
                table.insert(stack, { Depth = 0, Kind = "Code", Quote = "", TabStart = 0 })
                cursor += 1
            else
                if char == "\t" then
                    table.insert(literalTabs, cursor)
                end
                cursor += 1
            end
        else
            const special = string.find(text, SPECIAL, cursor)
            if special == nil then
                cursor = #text + 1
                break
            end
            cursor = special
            const token = string.sub(text, cursor, cursor)
            const comment = string.sub(text, cursor, cursor + 1) == "--"
            const bracket = if comment then cursor + 2 else cursor
            const equals = if comment or token == "[" then string.match(text, "^%[(=*)%[", bracket) else nil
            if equals ~= nil then
                const first = bracket + #equals + 2
                const last, finish = string.find(text, `]{equals}]`, first, true)
                if last == nil or finish == nil or (nul ~= nil and nul < last) then
                    break
                end
                if not comment then
                    allowTabs(first, last - 1)
                    closeString(last)
                end
                cursor = finish + 1
            elseif comment then
                const finish = string.find(text, "[\r\n]", cursor) or #text + 1
                if nul ~= nil and nul < finish then
                    break
                end
                cursor = finish
            elseif token == "[" then
                if string.sub(text, cursor + 1, cursor + 1) == "=" then
                    break
                end
                cursor += 1
            elseif token == '"' or token == "'" or token == "`" then
                table.insert(stack, {
                    Depth = 0,
                    Kind = "String",
                    Quote = token,
                    TabStart = #literalTabs
                })
                cursor += 1
            elseif token == "{" then
                frame.Depth += 1
                cursor += 1
            elseif token == "}" then
                if #stack > 1 and frame.Depth == 0 then
                    table.remove(stack)
                else
                    frame.Depth = math.max(0, frame.Depth - 1)
                end
                cursor += 1
            elseif token == "\0" then
                break
            else
                cursor += 1
            end
        end
    end

    -- Discard exemptions within any unclosed enclosing string, including nested strings
    -- in its interpolation expressions. Previously validated, independent literals remain.
    if #stack > 1 then
        const mark = stack[2].TabStart
        while #literalTabs > mark do
            table.remove(literalTabs)
        end
    end

    const lines: { number } = {}
    local line = 1
    local allowed = 1
    for index = 1, #text do
        const byte = string.byte(text, index)
        if byte == 13 or (byte == 10 and string.byte(text, index - 1) ~= 13) then
            line += 1
        elseif byte == 9 then
            if literalTabs[allowed] == index then
                allowed += 1
            elseif lines[#lines] ~= line then
                table.insert(lines, line)
            end
        end
    end
    return lines
end

return findNonLiteralTabLines
