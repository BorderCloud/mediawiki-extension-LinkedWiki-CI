-- @copyright (c) 2021 Bordercloud.com
-- @author Karima Rafes <karima.rafes@bordercloud.com>
-- @link https://www.mediawiki.org/wiki/Extension:LinkedWiki
-- @license CC-BY-SA-4.0

--[[
=============================================================================
 Tests of the MODULE-LEVEL Lua API of LinkedWiki:  linkedwiki.xxx(...)
 (functions called directly on the module, without linkedwiki.new())
=============================================================================

HOW IT WORKS
  * The module is called from a wiki page with {{#invoke:<module name>|tests}}.
  * Each test calls one function, then prints a verdict line:
        <n> RESULT : OK | KO
    When a test also prints the actual value, it looks like:
        <n> RESULT BEGIN :
        <actual value>
        END
        <n> RESULT : OK | KO
  * If a "KO" appears anywhere in the output page, at least one test failed.
    The number <n> is the first argument of the matching expectXxx(<n>, ...) call below.
  * "Found N triple" lines are informative; the check is the verdict line below them.

IMPORTANT: THE MODULE-LEVEL API IS A SHARED, STATEFUL SINGLETON
  The PHP side keeps ONE current state: config (dataset), subject, language, debug flag
  and last query. linkedwiki.setConfig / setSubject / setLang / setDebug change it, and
  getValue / getString / addPropertyWith* / removeSubject use it when their optional
  iriSubject argument is omitted. So the tests below depend on each other and must run
  in order.
  Objects created by linkedwiki.new() (see the test30 and test31 modules) do the opposite:
  they push their own state to the PHP side before every call (Linkedwiki:initConfig()).

REQUIREMENTS
  * A writable SPARQL endpoint configured as `config` below.
  * The tests insert and delete triples: NEVER run them on a production database.

FUNCTIONS OF linkedwiki.lua (module level) AND THEIR COVERAGE
  Tested here
    getCurrentIRI()                       IRI of the current wiki page (decoded URL)
    setConfig(iri)                        Select the dataset/endpoint used by the next calls
    explode(separator, str)               Split a string into a Lua array
    timeStamp(dateString)                 "YYYY-MM-DD" or "YYYY-MM-DDThh:mm:ss+zone" -> Unix timestamp (UTC)
    setSubject(iri)                       Default subject of the next calls
    removeSubject([iriSubject])           Delete all the triples of a subject
    addPropertyWithIri(p, iri, [subject])
    addPropertyWithLiteral(p, value, [type], [lang], [subject])
    getValue(p, [subject])                Values of a property, separated by ";"
    getString(p, [lang], [subject])       String value for a language
    getLastQuery()                        Last SPARQL query sent (used to check the literal syntax)
  NOT tested yet -> see the "TODO" blocks at the end of p.tests()
    setCurrentFrame / getCurrentFrame / getCurrentTitle, getConfig, getDefaultConfig,
    setEndpoint, setDebug / isDebug, setLang / getLang, query, loadData, getProtocol,
    isEmpty, concatWithComma, buildDivSimple, buildDiv, checkResult, loadStyles, print_r
  Tested in the test30 / test31 modules
    linkedwiki.new() and every method of the object returned by it.

DEBUG CONSOLE (Scribunto debug console on the module page)

    frame = mw.getCurrentFrame() -- Get a frame object
    newFrame = frame:newChild{ -- Get one with args
        title = 'test' ,
        args = {
            iri = 'http://serverdev-mediawiki1.localdomain/wiki/LinkedWikiTestTestPage0.9577795569981264'
        }
    }

    mw.log(p.tests(newFrame) )

]]

local p = {}

-- A single line break (a Lua long string that starts with a newline skips it,
-- so the empty line below gives exactly one "\n").
local newline = [[

]]

-- Visual separator between two groups of tests in the output page.
local SEPARATOR = string.rep("-", 76)


-- ===========================================================================
-- Comparison helpers (they return "OK" or "KO")
-- ===========================================================================

-- "OK" if the Lua PATTERN `litteral` is found in `query`.
-- Beware: `litteral` is a pattern, so "." matches any character.
function p.checkLiteral(query, litteral)
    if string.match(query, litteral) then
        return "OK"
    end
    return "KO"
end

-- "OK" if both values exist and are strictly equal.
function p.checkString(val1, val2)
    if val1 == nil or val2 == nil then
        return "KO"
    end
    if val1 == val2 then
        return "OK"
    end
    return "KO"
end

-- "OK" if both values exist and are equal as numbers ("1" and 1 are equal).
function p.checkNumber(val1, val2)
    if val1 == nil or val2 == nil then
        return "KO"
    end
    if tonumber(val1) == tonumber(val2) then
        return "OK"
    end
    return "KO"
end


-- ===========================================================================
-- Main test function
-- ===========================================================================

function p.tests(f)

    local linkedwiki = require 'linkedwiki'
    linkedwiki.setCurrentFrame(mw.getCurrentFrame())

    -- ---------------------------------------------------------------------
    -- Test environment
    -- ---------------------------------------------------------------------
    local endpoint = 'http://database-test1.localdomain:8890/sparql' -- SPARQL endpoint (informative)
    local config   = 'http://database-test1.localdomain/data'        -- LinkedWiki config / database id

    local xsd = 'http://www.w3.org/2001/XMLSchema#'

    -- Prefix of the test properties: property "1" is `pr .. '1'`, etc.
    local pr = 'http://database-test/Property:'

    -- ---------------------------------------------------------------------
    -- Report building
    -- ---------------------------------------------------------------------
    local html = '== TESTS ==' .. newline

    -- Starts a new group of tests (separator line + title).
    local function section(title)
        html = html .. SEPARATOR .. newline
        html = html .. "TEST : " .. title .. newline
    end

    -- Adds an informative line to the report (what the next test is going to do).
    local function note(text)
        html = html .. text .. newline
    end

    -- Verdict for a number (e.g. a count).
    local function expectNumber(id, actual, expected)
        html = html .. id .. " RESULT : " .. p.checkNumber(actual, expected) .. newline
    end

    -- Prints the actual string, then the verdict.
    local function expectString(id, actual, expected)
        html = html .. id .. " RESULT BEGIN : " .. newline .. tostring(actual) .. newline .. "END" .. newline
        html = html .. "RESULT : " .. p.checkString(actual, expected) .. newline
    end

    -- Verdict for a string, without printing the actual value.
    local function expectSame(id, actual, expected)
        html = html .. id .. " RESULT : " .. p.checkString(actual, expected) .. newline
    end

    -- Verdict on the LAST SPARQL query sent: it must contain `literal`
    -- (used to check how a value is written in SPARQL: language tag, datatype...).
    local function expectLastQueryContains(id, literal)
        local query = linkedwiki.getLastQuery()
        mw.log(query)
        html = html .. id .. " RESULT : " .. p.checkLiteral(query, literal) .. newline
    end

    -- `valueInDB` is a ";"-separated list as returned by getValue(): count its items.
    local function expectTripleCount(id, valueInDB, expectedCount)
        local arr = linkedwiki.explode(";", valueInDB)
        note("RESULT : Found " .. #arr .. " triple")
        expectNumber(id, #arr, expectedCount)
        return arr
    end

    --linkedwiki.setDebug(true)

    -- ---------------------------------------------------------------------
    -- Subject under test
    -- ---------------------------------------------------------------------
    -- The IRI can be forced with the argument `iri` (see the debug console above).
    -- This is only displayed: the subject really used below is the current page.
    local requestedSubject = f.args.iri or linkedwiki.getCurrentIRI()
    note("TEST : linkedwiki.getCurrentIRI()")
    note("RESULT : " .. requestedSubject)

    -- From now on, the module-level functions use the database `config`.
    linkedwiki.setConfig(config)

    -- Subject used by all the tests: the current page.
    local subject = linkedwiki.getCurrentIRI()


    -- =====================================================================
    -- explode(separator, str)
    -- =====================================================================
    section("linkedwiki.explode")

    -- Test 1 | empty string -> 0 element
    expectNumber(1, #linkedwiki.explode(";", ""), 0)
    -- Test 2 | one element, no separator -> 1 element
    expectNumber(2, #linkedwiki.explode(";", "el1"), 1)
    -- Test 3 | two elements -> 2 elements
    expectNumber(3, #linkedwiki.explode(";", "el1;el2"), 2)


    -- =====================================================================
    -- timeStamp(dateString)
    -- Converts a date or a dateTime into a Unix timestamp in seconds (UTC).
    -- The time zone of a dateTime ("+02:00", "Z") is taken into account.
    -- =====================================================================
    section("linkedwiki.timeStamp")

    -- Prints "CHECK: timestamp(date) = expected" and the actual value, then the verdict.
    local function expectTimeStamp(id, dateString, expectedTimeStamp)
        local timeStamp = linkedwiki.timeStamp(dateString)
        note("CHECK : timestamp(" .. dateString .. ') = ' .. expectedTimeStamp)
        note(tostring(timeStamp))
        expectNumber(id, timeStamp, expectedTimeStamp)
    end

    -- Test 4 | 1 year after the epoch (1970 is not a leap year): 365 days = 31536000 s
    expectTimeStamp(4, "1971-01-01", "31536000")
    -- Test 5 | 2 years after the epoch: 730 days = 63072000 s
    expectTimeStamp(5, "1972-01-01", "63072000")
    -- Test 6 | 1970-01-11 01:10:00 at +02:00 = 1970-01-10 23:10:00 UTC
    --          = 10 days (864000 s) + 1h10 (4200 s) - 2 h (7200 s) = 861000 s
    expectTimeStamp(6, "1970-01-11T01:10:00+02:00", "861000")

    -- Test 7 | a date without time is midnight UTC: same timestamp as the "Z" dateTime
    note("CHECK : 1970-01-01==1970-01-01T00:00:00Z")
    expectNumber(7, linkedwiki.timeStamp("1970-01-01"), linkedwiki.timeStamp("1970-01-01T00:00:00Z"))


    -- =====================================================================
    -- getValue / addPropertyWithIri / removeSubject
    -- with an EXPLICIT subject (last argument)
    -- =====================================================================
    section("getValue & addPropertyWithIri without default subject")

    mw.log(linkedwiki.removeSubject(subject)) -- start with an empty subject

    -- Test 8 | 1 triple inserted -> getValue returns 1 value
    note("Insert " .. pr .. 'Test')
    mw.log(linkedwiki.addPropertyWithIri(pr .. 'type', pr .. 'Test', subject))
    expectTripleCount(8, linkedwiki.getValue(pr .. 'type', subject), 1)
    --mw.log(linkedwiki.getLastQuery())

    -- Test 9 | 2nd triple, same property -> getValue returns 2 values (";"-separated)
    note("Insert " .. pr .. 'Test2')
    mw.log(linkedwiki.addPropertyWithIri(pr .. 'type', pr .. 'Test2', subject))
    expectTripleCount(9, linkedwiki.getValue(pr .. 'type', subject), 2)

    -- Test 10 | removeSubject(subject) -> no value left
    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject(subject))
    expectTripleCount(10, linkedwiki.getValue(pr .. 'type', subject), 0)


    -- =====================================================================
    -- getValue / addPropertyWithIri / removeSubject
    -- with the DEFAULT subject (set with setSubject)
    -- =====================================================================
    section("getValue & addPropertyWithIri with default subject")

    linkedwiki.setSubject(subject)
    linkedwiki.removeSubject() -- delete all triples of this subject

    -- Test 11 | 1 triple
    note("Insert " .. pr .. 'Test')
    mw.log(linkedwiki.addPropertyWithIri(pr .. 'type', pr .. 'Test'))
    expectTripleCount(11, linkedwiki.getValue(pr .. 'type'), 1)

    -- Test 12 | 2 triples
    note("Insert " .. pr .. 'Test2')
    mw.log(linkedwiki.addPropertyWithIri(pr .. 'type', pr .. 'Test2'))
    expectTripleCount(12, linkedwiki.getValue(pr .. 'type'), 2)

    -- Test 13 | removeSubject() -> 0 triple
    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject())
    expectNumber(13, #linkedwiki.explode(";", linkedwiki.getValue(pr .. 'type')), 0)


    -- =====================================================================
    -- addPropertyWithLiteral(iriProperty, value, type, tagLang, iriSubject)
    -- + getValue to check that the triple is really in the database.
    -- The tests below look at the LAST SPARQL query to check how the literal is
    -- written ("""text"""@en, "2"^^<xsd:decimal>, ...).
    -- Default language: "en" (see extension.json).
    -- =====================================================================
    local pT = ''       -- property of the current test
    local litteral = '' -- literal expected in the SPARQL query (a Lua pattern)
    local arr = {}

    section("getValue & addPropertyWithLiteral : text with lang tag")

    -- Tests 14-15 | no language given -> default language "en"
    pT = pr .. '1'
    litteral = '"""text"""@en'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"text")')
    note("Insert text === " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, "text"))
    expectLastQueryContains(14, litteral)
    expectTripleCount(15, linkedwiki.getValue(pT), 1)

    -- Tests 16-17 | type = nil -> default language "en"
    pT = pr .. '2'
    litteral = '"""text"""@en'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"text",nil)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, "text", nil))
    expectLastQueryContains(16, litteral)
    expectTripleCount(17, linkedwiki.getValue(pT), 1)

    -- Tests 18-19 | explicit language "fr"
    pT = pr .. '3'
    litteral = '"""text"""@fr'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"text",nil,"fr")')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, "text", nil, "fr"))
    expectLastQueryContains(18, litteral)
    expectTripleCount(19, linkedwiki.getValue(pT), 1)

    -- Tests 20-21 | language = "" -> NO language tag
    pT = pr .. '4'
    litteral = '"""text"""'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"text",nil,"")')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, "text", nil, ""))
    expectLastQueryContains(20, litteral)
    expectTripleCount(21, linkedwiki.getValue(pT), 1)

    -- Tests 22-23 | type = nil, language = nil
    -- NOTE: the pattern '"""text"""' also matches a literal WITH a language tag,
    -- so tests 20-25 cannot detect a wrongly added "@en" (see TODO-A at the end).
    pT = pr .. '5'
    litteral = '"""text"""'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"text",nil,nil)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, "text", nil, nil))
    expectLastQueryContains(22, litteral)
    expectTripleCount(23, linkedwiki.getValue(pT), 1)

    -- Tests 24-25 | same call as tests 22-23 on another property (duplicate kept as is)
    pT = pr .. '6'
    litteral = '"""text"""'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"text",nil,nil)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, "text", nil, nil))
    expectLastQueryContains(24, litteral)
    expectTripleCount(25, linkedwiki.getValue(pT), 1)

    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject())


    -- =====================================================================
    -- addPropertyWithLiteral : integers (number, string and xsd:int)
    -- =====================================================================
    section("addPropertyWithLiteral : integer")

    -- Tests 26-27 | a Lua number 2
    pT = pr .. '7'
    litteral = '2'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',2)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, 2))
    expectLastQueryContains(26, litteral)
    expectTripleCount(27, linkedwiki.getValue(pT), 1)

    -- Tests 28-29 | the string "2"
    pT = pr .. '8'
    litteral = '2'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"2")')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, litteral))
    expectLastQueryContains(28, litteral)
    expectTripleCount(29, linkedwiki.getValue(pT), 1)

    -- Tests 30-31 | the string "2" with the type xsd:int
    pT = pr .. '9'
    litteral = '2'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"2",xsd:int)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, litteral, xsd .. "int"))
    expectLastQueryContains(30, litteral)
    expectTripleCount(31, linkedwiki.getValue(pT), 1)

    -- Test 32 | "Yo" is not an xsd:int -> an error is raised (message built by the PHP side
    -- and re-thrown by linkedwiki.checkResult). pcall returns (false, errorMessage).
    pT = pr .. '9Error'
    local ok32, err32 = pcall(function()
        linkedwiki.addPropertyWithLiteral(pT, "Yo", xsd .. "int")
    end)
    expectString(32, err32,
        'Error, it is not a number with the type xsd:int (example \'14\'): Yo')

    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject())


    -- =====================================================================
    -- addPropertyWithLiteral : decimals
    -- =====================================================================
    section("addPropertyWithLiteral : decimal")

    -- Tests 33-35 | 2 with the type xsd:decimal -> written "2"^^<xsd:decimal>
    pT = pr .. '8'
    litteral = '"2"^^<' .. xsd .. "decimal" .. '>'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',2,xsd:decimal)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, 2, xsd .. "decimal"))
    expectLastQueryContains(33, litteral)
    arr = expectTripleCount(34, linkedwiki.getValue(pT), 1)
    expectNumber(35, arr[1], 2)
    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject())

    -- Tests 36-38 | the Lua number 2.1 without type -> written 2.1 (the "." is a wildcard here)
    pT = pr .. '9'
    litteral = '2.1'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',2.1)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, 2.1))
    expectLastQueryContains(36, litteral)
    arr = expectTripleCount(37, linkedwiki.getValue(pT), 1)
    expectNumber(38, arr[1], 2.1)
    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject())

    -- Tests 39-41 | 2.1 with the type xsd:decimal -> "2.1"^^<xsd:decimal>
    pT = pr .. '10'
    litteral = '"2.1"^^<' .. xsd .. "decimal" .. '>'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',2.1,xsd:decimal)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, 2.1, xsd .. "decimal"))
    expectLastQueryContains(39, litteral)
    arr = expectTripleCount(40, linkedwiki.getValue(pT), 1)
    expectNumber(41, arr[1], 2.1)

    -- Test 42 | "2,1" (decimal comma) is not an xsd:decimal -> error
    pT = pr .. '10Error'
    local ok42, err42 = pcall(function()
        linkedwiki.addPropertyWithLiteral(pT, "2,1", xsd .. "decimal")
    end)
    expectString(42, err42,
        'Error, it is not a number with the type xsd:decimal (example \'20.25\' or \'20\'): 2,1')

    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject())


    -- =====================================================================
    -- addPropertyWithLiteral / getValue with an EXPLICIT subject (5th / 2nd argument)
    -- =====================================================================
    section("addPropertyWithLiteral without default subject")

    local subject2 = linkedwiki.getCurrentIRI() .. "2"

    -- Tests 43-45 | the triple is stored on subject2, not on the default subject
    pT = pr .. '11'
    litteral = '2'
    note('Call  Linkedwiki.addPropertyWithLiteral(' .. pT .. ',2,nil,nil,subject2)')
    note("Insert " .. litteral)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, 2, nil, nil, subject2))
    expectLastQueryContains(43, litteral)
    arr = expectTripleCount(44, linkedwiki.getValue(pT, subject2), 1)
    expectNumber(45, arr[1], 2)

    -- NOTE: removeSubject() without argument deletes the DEFAULT subject only, so the
    -- triple of subject2 stays in the database after this test (see TODO-B at the end).
    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject())


    -- =====================================================================
    -- getString(iriProperty, tagLang, iriSubject)
    -- Several strings in different languages on the same property.
    -- =====================================================================
    section("text with lang tag + function getString")

    pT = pr .. '12'
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"text")')
    note('Call Linkedwiki.addPropertyWithLiteral(' .. pT .. ',"text2",nil,"fr")')
    mw.log(linkedwiki.addPropertyWithLiteral(pT, "text"))          -- "text"@en (default language)
    mw.log(linkedwiki.addPropertyWithLiteral(pT, "text2", nil, "fr")) -- "text2"@fr

    -- Test 46 | getValue returns both strings, whatever their language
    expectTripleCount(46, linkedwiki.getValue(pT), 2)
    -- Test 47 | getString without language -> default language (en)
    expectSame(47, linkedwiki.getString(pT), "text")
    -- Test 48 | getString for "en"
    expectSame(48, linkedwiki.getString(pT, "en"), "text")
    -- Test 49 | getString for "fr"
    expectSame(49, linkedwiki.getString(pT, "fr"), "text2")
    -- Test 50 | getString for "fr" with an explicit subject
    expectSame(50, linkedwiki.getString(pT, "fr", subject), "text2")

    note("TEST : removeSubject")
    mw.log(linkedwiki.removeSubject())


    -- =====================================================================
    -- MISSING TESTS (not implemented yet)
    -- Each block below is a test to write for a function of linkedwiki.lua
    -- that no test calls. Remove the "-- " prefix of a block to enable it
    -- (and give it a free number). "Expected" values come from reading the code of
    -- linkedwiki.lua; values marked "to confirm" must be checked on a real wiki.
    -- =====================================================================

    -- TODO-A addPropertyWithLiteral: strict check of the absence of a language tag.
    --   Tests 20-25 use the pattern '"""text"""' which also matches '"""text"""@en'.
    --   Anchor it so that nothing follows the literal:
    --     pT = pr .. 'NoLang'
    --     mw.log(linkedwiki.addPropertyWithLiteral(pT, "text", nil, ""))
    --     expectNumber("TODO-A", linkedwiki.getLastQuery():find('"""text"""[^@]') and 1 or 0, 1)

    -- TODO-B removeSubject(subject2): clean the data written by the test 43.
    --     mw.log(linkedwiki.removeSubject(subject2))
    --     expectNumber("TODO-B", #linkedwiki.explode(";", linkedwiki.getValue(pr .. '11', subject2)), 0)

    -- TODO-C getConfig / getDefaultConfig / setEndpoint
    --     linkedwiki.setConfig(config)
    --     expectString("TODO-C1", linkedwiki.getConfig(), config)
    --     expectNumber("TODO-C2", linkedwiki.isEmpty(linkedwiki.getDefaultConfig()) and 0 or 1, 1)
    --     -- setEndpoint is the legacy way to choose the endpoint (setConfig replaces it):
    --     -- linkedwiki.setEndpoint(endpoint)  -- then check getLastQuery()/getValue still work (to confirm)
    --     linkedwiki.setConfig(config) -- restore the state

    -- TODO-D setLang / getLang (language used when no tagLang is given)
    --     local defaultLang = linkedwiki.getLang()
    --     expectString("TODO-D1", defaultLang, "en")            -- default language, see extension.json
    --     linkedwiki.setLang("fr")
    --     expectString("TODO-D2", linkedwiki.getLang(), "fr")
    --     mw.log(linkedwiki.addPropertyWithLiteral(pr .. 'Lang', "texte"))
    --     expectLastQueryContains("TODO-D3", '"""texte"""@fr')  -- the new default language is used
    --     linkedwiki.setLang(defaultLang)                       -- restore the state
    --     mw.log(linkedwiki.removeSubject())

    -- TODO-E setDebug / isDebug (module level)
    --     linkedwiki.setDebug(true)
    --     expectNumber("TODO-E1", linkedwiki.isDebug() and 1 or 0, 1)
    --     linkedwiki.setDebug(false)
    --     expectNumber("TODO-E2", linkedwiki.isDebug() and 1 or 0, 0)

    -- TODO-F query(q): free SPARQL query (the shape of the returned value is defined
    --   by the PHP side: to confirm and then test it).
    --     mw.log(linkedwiki.addPropertyWithIri(pr .. 'type', pr .. 'Test'))
    --     local rows = linkedwiki.query('SELECT ?o WHERE { <' .. subject .. '> <' .. pr .. 'type> ?o }')
    --     expectLastQueryContains("TODO-F", 'SELECT')
    --     mw.log(linkedwiki.removeSubject())

    -- TODO-G loadData(titles): loads the RDF data of wiki pages into the database
    --   (see Special:RDFSave / the PHP side to define the exact input and the expected
    --   triples: to confirm).

    -- TODO-H getProtocol(): protocol of the wiki, used by checkImage to rewrite http(s):// URLs
    --     expectNumber("TODO-H", string.match(linkedwiki.getProtocol(), '^https?:$') and 1 or 0, 1) -- to confirm ("http:" / "https:")

    -- TODO-I getCurrentFrame / setCurrentFrame / getCurrentTitle
    --     local frame = mw.getCurrentFrame()
    --     linkedwiki.setCurrentFrame(frame)
    --     expectNumber("TODO-I1", linkedwiki.getCurrentFrame() == frame and 1 or 0, 1)
    --     expectString("TODO-I2", mw.uri.decode(linkedwiki.getCurrentTitle():fullUrl()), linkedwiki.getCurrentIRI())

    -- TODO-J isEmpty(s): true for nil and '', false otherwise
    --     expectNumber("TODO-J1", linkedwiki.isEmpty(nil) and 1 or 0, 1)
    --     expectNumber("TODO-J2", linkedwiki.isEmpty('') and 1 or 0, 1)
    --     expectNumber("TODO-J3", linkedwiki.isEmpty('a') and 1 or 0, 0)

    -- TODO-K explode: edge cases
    --     expectNumber("TODO-K1", linkedwiki.explode('', 'abc') == false and 1 or 0, 1) -- empty separator -> false
    --     expectNumber("TODO-K2", #linkedwiki.explode(';', 'a;'), 2)                    -- trailing separator -> an empty last element
    --     expectString("TODO-K3", linkedwiki.explode(';', 'a;b;c')[3], 'c')

    -- TODO-L timeStamp: invalid values, one-digit month/day, negative offset
    --     expectNumber("TODO-L1", linkedwiki.timeStamp("Truc") == nil and 1 or 0, 1)           -- not a date -> nil
    --     expectNumber("TODO-L2", linkedwiki.timeStamp("1970-1-2"), 86400)                      -- "%d?%d" accepts 1 digit
    --     expectNumber("TODO-L3", linkedwiki.timeStamp("1970-01-01T00:00:00-05:00"), 18000)     -- 00:00 at -05:00 = 05:00 UTC
    --     -- KNOWN BUG: the minutes of a NEGATIVE offset have the wrong sign
    --     -- (-05:30 is computed as -04:30). Expected 19800, the code currently returns 16200.
    --     expectNumber("TODO-L4", linkedwiki.timeStamp("1970-01-01T00:00:00-05:30"), 19800)

    -- TODO-M concatWithComma(tab, tabOrder)
    --     expectString("TODO-M1", linkedwiki.concatWithComma({a = "x", b = "y"}, {"a", "b"}), "x, y")
    --     expectString("TODO-M2", linkedwiki.concatWithComma({a = "x", b = "y"}, {"b", "a"}), "y, x")
    --     expectString("TODO-M3", linkedwiki.concatWithComma({a = "x"}, {"a", "missing"}), "x") -- unknown keys are skipped
    --     expectString("TODO-M4", linkedwiki.concatWithComma({}), "")

    -- TODO-N buildDivSimple(isDifferent, html, valueInDB) (the other check* tests use it indirectly)
    --     expectString("TODO-N1", linkedwiki.buildDivSimple(false, "x", ""),
    --         '<div class="mw-ext-linkedwiki-value-equal">x</div>')
    --     expectString("TODO-N2", linkedwiki.buildDivSimple(true, "x", "db"),
    --         '<div class="mw-ext-linkedwiki-new-value mw-ext-linkedwiki-tooltip" data-toggle="tooltip" data-placement="bottom" title="Currently in DB: db">x</div>')
    --     expectString("TODO-N3", linkedwiki.buildDivSimple(false, "", ""), "")  -- nothing to print -> ''
    --     -- a blank-node value like "t123" gives the "unknown value" tooltip instead (message text: to confirm):
    --     -- linkedwiki.buildDivSimple(true, "x", "t123")

    -- TODO-O buildDiv(countInWiki, tabHtmlInWiki, countInDB, tabHtmlInDB, tabTitleInDB, tabOrder)
    --     local order = {"a", "b"}
    --     -- wiki only -> "new value"
    --     expectString("TODO-O1", linkedwiki.buildDiv(1, {a = "x"}, 0, {}, {}, order),
    --         '<div class="mw-ext-linkedwiki-new-value">x</div>')
    --     -- DB only -> "equal"
    --     expectString("TODO-O2", linkedwiki.buildDiv(0, {}, 1, {b = "y"}, {b = "Y"}, order),
    --         '<div class="mw-ext-linkedwiki-value-equal">y</div>')
    --     -- wiki + DB -> "new value" + tooltip listing the DB titles
    --     expectString("TODO-O3", linkedwiki.buildDiv(1, {a = "x"}, 1, {b = "y"}, {b = "Y"}, order),
    --         '<div class="mw-ext-linkedwiki-new-value mw-ext-linkedwiki-tooltip" data-toggle="tooltip" data-placement="bottom" title="Currently in DB: Y">x, y</div>')
    --     expectString("TODO-O4", linkedwiki.buildDiv(0, {}, 0, {}, {}, order), "")

    -- TODO-P checkResult(result, errorMessage): returns the result, or raises the error
    --     expectString("TODO-P1", linkedwiki.checkResult("x"), "x")
    --     local ok, err = pcall(linkedwiki.checkResult, nil, "boom")
    --     expectNumber("TODO-P2", (not ok and string.find(tostring(err), "boom", 1, true)) and 1 or 0, 1)

    -- TODO-Q print_r(t) and loadStyles(): they only log / register a style, smoke tests
    --     expectNumber("TODO-Q1", pcall(linkedwiki.print_r, {a = 1, b = {c = 2}}) and 1 or 0, 1)
    --     expectNumber("TODO-Q2", pcall(linkedwiki.loadStyles) and 1 or 0, 1)


    --return html
    -- The report is escaped and wrapped in <pre> so that the page shows it as raw text.
    return "<pre>" .. mw.text.nowiki(mw.text.encode(html)) .. "</pre>"
end

return p