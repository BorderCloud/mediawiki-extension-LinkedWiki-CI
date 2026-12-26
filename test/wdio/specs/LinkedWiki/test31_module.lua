-- @copyright (c) 2021 Bordercloud.com
-- @author Karima Rafes <karima.rafes@bordercloud.com>
-- @link https://www.mediawiki.org/wiki/Extension:LinkedWiki
-- @license CC-BY-SA-4.0

--[[
=============================================================================
 Integration tests for the Lua API of the LinkedWiki extension
=============================================================================

HOW IT WORKS
  * The module is called from a wiki page with {{#invoke:<module name>|tests}}.
  * Each test calls one LinkedWiki function, then compares the returned wikitext/HTML
    with the expected string.
  * For every test the page prints:
        <n> RESULT BEGIN :
        <actual value returned by LinkedWiki>
        END
        RESULT : OK | KO1 | KO2
    "OK"  -> the actual value is exactly the expected one.
    "KO1" -> the actual value or the expected value is nil.
    "KO2" -> both values exist but are different.
  * If a "KO" appears anywhere in the output page, at least one test failed.
    Look at the "<n> RESULT BEGIN" block just above it to see the actual value, and
    compare it with the expected string passed to the matching expectEqual() call below.

REQUIREMENTS
  * The wiki must have the LinkedWiki extension and a SPARQL endpoint that can be
    written to (see ENDPOINT / CONFIG below).
  * The tests write triples into that database and delete them (removeSubject), so they
    must NEVER be run against a production database.
  * The tests are stateful and must run in order: most tests depend on the triples
    inserted by the previous ones (see the "DB state" comments).

ADDITIONAL REQUIREMENTS (besides a writable SPARQL endpoint)
  * The ParserFunctions extension: dates are formatted with {{#time:}} and {{#iferror:}}.
  * The wiki content language must be English: the tooltips come from the i18n messages
    "linkedwiki-lua-tooltip-db-currently-value" ("Currently in DB: $1") and the error
    messages of the dates ("linkedwiki-lua-date-error", ...).
  * Network access to Wikidata (config http://www.wikidata.org): tests 33 to 39 and 49 to 51
    read labels or dates from Wikidata, so they can also fail when Wikidata changes.

THE OBJECT API TESTED HERE (see linkedwiki.lua, object created by linkedwiki.new())
  linkedwiki.new(subject, config, tagLang, debug)  Object bound to an RDF subject, a config
                                                   (database) and a language.
  Module level
    linkedwiki.setCurrentFrame(frame)   Gives the Scribunto frame to the extension (workaround
                                        of the bug T264413 of MediaWiki 1.35).
    linkedwiki.getCurrentIRI()          IRI of the wiki page being rendered.
    linkedwiki.getLastQuery()           Last SPARQL query sent (useful for debugging).
    linkedwiki.setDebug(bool)           Enables the extension's debug output.

  Writing to the database
    obj:removeSubject()                          Deletes every triple of the subject.
    obj:addProperty(p, value, datatype)          Typed literal, no language tag
                                                 (= addPropertyWithLiteral(p, value, datatype, '')).
    obj:addPropertyWithLiteral(p, value, datatype, lang)
    obj:addPropertyString(p, value, lang)        String, optional language tag
                                                 (= addPropertyWithLiteral(p, value, nil, lang)).
    obj:addPropertyWithIri(p, iri)               Triple whose object is an IRI.

  Comparing a wiki value with the database ("check" functions)
    Every check function reads the value stored in the database for the property, compares it
    with what the editor typed in the wiki (valueInWiki) and returns wikitext/HTML:
      - '' (nothing)       for the lists and links when both are empty;
      - "value-equal"      when the wiki and the database agree;
      - "new-value"        when the wiki has something the database does not have;
      - "new-value" + tooltip "Currently in DB: ..." when the database has other values.
      - when the wiki value is empty and the database is not, the database value is printed
        (as "value-equal" for lists and items, without class for checkValue and checkDate).
    A check function that finds a difference also marks the object as "database not up to
    date" (see getMaintenanceCategory).
    obj:checkValue(p, valueInWiki)                         Value compared as a string.
    obj:checkString(p, valueInWiki, lang)                  String in a given language.
    obj:checkLabelOfInternLink(link, pLabel, labelInWiki, lang)
                                                           The link is fixed; the label of the
                                                           link is stored in the DB (a string).
    obj:checkIriOfExternLink(label, pLink, linkInWiki)     The label is fixed; the IRI of the
                                                           link is stored in the DB.
    obj:checkImage(p, valueInWiki)                         Image URL (the width/height of an
                                                           older version no longer exist).
    obj:checkTitle(p, titlesInWiki, lang)                  ";"-separated wiki page titles.
    obj:checkUser(p, usersInWiki, lang)                    ";"-separated user names (+ e-mails).
    obj:checkItem(p, itemsInWiki, lang)                    ";"-separated Wikidata items (Q-ids)
                                                           or free text.
    obj:checkDate(p, dateInWiki, format)                   xsd:date / xsd:dateTime value.
    obj:printDateInWiki(dateInWiki, dateInDB, format)      Compares two given dates, without
                                                           reading the database.

FUNCTIONS OF THE OBJECT NOT TESTED HERE -> see the "TODO" blocks at the end of p.tests()
    checkLink and checkExternLink (deprecated), renderImageInWikiText, getMaintenanceCategory,
    getValue / getString / query / loadData of the object, and the branches listed in the TODOs.
    (The module-level functions are tested in the test29 module, the state of the object
    -- subject, config, language, debug -- in the test30 module.)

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
-- Comparison helpers (they return "OK" or a "KO..." code)
-- ===========================================================================

-- Returns "OK" if the Lua pattern `litteral` is found in `query`, otherwise "KO".
-- (Kept for compatibility; not used by the tests below.)
function p.checkLiteral(query, litteral)
    if string.match(query, litteral) then
        return "OK"
    end
    return "KO"
end

-- Strict string comparison.
--   "KO1": one of the two values is nil
--   "KO2": the values are different
--   "OK" : the values are identical
function p.checkString(val1, val2)
    if val1 == nil or val2 == nil then
        return "KO1"
    end
    if val1 == val2 then
        return "OK"
    end
    return "KO2"
end

-- Prefix comparison: "OK" if `val1` STARTS WITH `val2`.
-- Useful when the end of the actual value is not stable or not interesting
-- (e.g. an error message followed by a variable part).
--   "KO1": one of the two values is nil
--   "KO2": `val1` does not start with `val2`
function p.checkSubString(val1, val2)
    if val1 == nil or val2 == nil then
        return "KO1"
    end
    -- Keep only the first #val2 characters of val1, then compare.
    local beginningOfVal1 = string.sub(val1, 1, #val2)
    if beginningOfVal1 == val2 then
        return "OK"
    end
    return "KO2"
end

-- Numeric comparison ("1" and 1 are equal). Returns "OK" or "KO".
-- (Kept for compatibility; not used by the tests below.)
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
-- Builders of the expected HTML
-- These functions only build the strings that LinkedWiki is expected to return,
-- so each test below shows WHAT is expected rather than a wall of markup.
-- ===========================================================================

-- Base URL of the wiki used by the test server (used in the generated page links).
local WIKI_URL = 'http://serverdev-mediawiki1.localdomain/wiki/'

-- Value typed in the wiki but absent from the database.
local function newValue(content)
    return '<div class="mw-ext-linkedwiki-new-value">' .. content .. '</div>'
end

-- Value typed in the wiki and identical to the one in the database.
local function equalValue(content)
    return '<div class="mw-ext-linkedwiki-value-equal">' .. content .. '</div>'
end

-- Value typed in the wiki that differs from the database: a tooltip shows the DB value.
local function newValueWithTooltip(content, valueInDB)
    return '<div class="mw-ext-linkedwiki-new-value mw-ext-linkedwiki-tooltip"'
        .. ' data-toggle="tooltip" data-placement="bottom"'
        .. ' title="Currently in DB: ' .. valueInDB .. '">'
        .. content .. '</div>'
end

-- External-style link rendered by MediaWiki: [url label] inside a "plainlinks" span.
local function plainLink(url, label)
    return '<span class="plainlinks">[' .. url .. ' ' .. label .. ']</span>'
end

-- Link to a Wikidata item: label (via sitelink redirect) followed by "(Qxx)".
local function wikidataItem(qid, label)
    return plainLink('https://www.wikidata.org/wiki/Special:GoToLinkedPage/enwiki/' .. qid, label)
        .. '<span class="plainlinks"><small>([http://www.wikidata.org/entity/' .. qid .. ' ' .. qid .. '])</small></span>'
end

-- Small envelope icon linking to an e-mail address (shown next to a user).
local function mailIcon(email)
    return '<sub><span class="plainlinks" style="font-size: large;">[mailto:' .. email .. ' &#9993;]</span></sub>'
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

    -- Namespaces
    local xsd  = 'http://www.w3.org/2001/XMLSchema#'
    local rdfs = 'http://www.w3.org/2000/01/rdf-schema#'
    local wdt  = 'http://www.wikidata.org/prop/direct/'
    local wd   = 'http://www.wikidata.org/entity/'

    -- Prefix of the test properties: property N is `pr .. N` (one per check function).
    local pr = 'http://database-test/TestFunction:'

    -- ---------------------------------------------------------------------
    -- Report building
    -- ---------------------------------------------------------------------
    local html = '== TESTS ==' .. newline

    -- Starts a new group of tests (separator line + title).
    local function section(title)
        html = html .. SEPARATOR .. newline
        html = html .. "TEST : " .. title .. newline
    end

    -- Records one test: prints the actual `result`, then OK/KO against `expected`.
    -- `id` is the test number, to be found in the output page when a KO appears.
    local function expectEqual(id, result, expected)
        html = html .. id .. " RESULT BEGIN : " .. newline .. result .. newline .. "END" .. newline
        html = html .. "RESULT : " .. p.checkString(result, expected) .. newline
    end

    -- Same as expectEqual, but only the beginning of `result` has to match.
    local function expectStartsWith(id, result, expectedBeginning)
        html = html .. id .. " RESULT BEGIN : " .. newline .. result .. newline .. "END" .. newline
        html = html .. "RESULT : " .. p.checkSubString(result, expectedBeginning) .. newline
    end

    --linkedwiki.setDebug(true)

    -- ---------------------------------------------------------------------
    -- Subject under test
    -- ---------------------------------------------------------------------
    -- The IRI can be forced with the argument `iri` (see the debug console above).
    -- This is only displayed: the real subject is always the current page.
    local requestedSubject = f.args.iri or linkedwiki.getCurrentIRI()
    html = html .. "TEST : f.args.iri or linkedwiki.getCurrentIRI()" .. newline
    html = html .. "RESULT : " .. requestedSubject .. newline

    -- Subject used by all the tests: the current page, stored in database `config`.
    local subject = linkedwiki.getCurrentIRI()
    local objTest = linkedwiki.new(subject, config)

    -- Two other wiki pages, used as objects of the tests on titles.
    -- (Re-created with the `config` argument in the checkTitle section.)
    local pTObjTemp1 = mw.title.new("Title1"):fullUrl()
    local pTObjTemp2 = mw.title.new("Title2"):fullUrl()
    local ObjTemp1 = linkedwiki.new(pTObjTemp1)
    local ObjTemp2 = linkedwiki.new(pTObjTemp2)

    -- Start from a clean database: remove every triple of the test subject.
    mw.log(objTest:removeSubject())

    local valueInWiki = 0 -- what the editor typed in the wiki (reassigned before each test)
    local result = ""     -- what LinkedWiki returns
    local pT = ""         -- the property used by the current group of tests


    -- =====================================================================
    -- checkValue(property, valueInWiki)
    -- Plain value (number). Property: TestFunction:1
    -- =====================================================================
    section("checkValue")
    pT = pr .. '1'

    -- Test 1 | DB: empty | wiki: "1" -> new value
    valueInWiki = "1"
    result = objTest:checkValue(pT, valueInWiki)
    expectEqual(1, result, newValue('1'))

    mw.log(objTest:addPropertyWithLiteral(pT, 1)) -- DB: 1

    -- Test 2 | DB: 1 | wiki: "1" -> identical
    valueInWiki = "1"
    result = objTest:checkValue(pT, valueInWiki)
    expectEqual(2, result, equalValue('1'))

    -- Test 3 | DB: 1 | wiki: "2" -> different, tooltip shows the DB value
    valueInWiki = "2"
    result = objTest:checkValue(pT, valueInWiki)
    expectEqual(3, result, newValueWithTooltip('2', '1'))


    -- =====================================================================
    -- checkString(property, valueInWiki, tagLang)
    -- String, with or without a language tag. Property: TestFunction:2
    -- =====================================================================
    section("checkString")
    pT = pr .. '2'

    -- Test 4 | DB: empty | wiki: "test" -> new value
    valueInWiki = "test"
    result = objTest:checkString(pT, valueInWiki)
    expectEqual(4, result, newValue('test'))

    --mw.log(objTest:addPropertyWithLiteral(pT,"test"))
    mw.log(objTest:addPropertyString(pT, "test")) -- DB: "test"

    -- Test 5 | DB: "test" | wiki: "test" -> identical
    valueInWiki = "test"
    result = objTest:checkString(pT, valueInWiki)
    expectEqual(5, result, equalValue('test'))

    -- Test 6 | DB: "test" | wiki: "testDifferent" -> different
    valueInWiki = "testDifferent"
    result = objTest:checkString(pT, valueInWiki)
    expectEqual(6, result, newValueWithTooltip('testDifferent', 'test'))

    --mw.log(objTest:addPropertyWithLiteral(pT,"testfr",nil,"fr"))
    mw.log(objTest:addPropertyString(pT, "testfr", "fr")) -- DB: "test", "testfr"@fr

    -- Test 7 | DB: "testfr"@fr | wiki: "testfr" (lang "fr") -> identical
    valueInWiki = "testfr"
    result = objTest:checkString(pT, valueInWiki, "fr")
    expectEqual(7, result, equalValue('testfr'))

    -- Test 8 | DB: "testfr"@fr | wiki: "testfrDifferent" (lang "fr") -> different
    valueInWiki = "testfrDifferent"
    result = objTest:checkString(pT, valueInWiki, "fr")
    expectEqual(8, result, newValueWithTooltip('testfrDifferent', 'testfr'))


    -- =====================================================================
    -- checkLabelOfInternLink(link, propertyOfLabel, labelInWiki, tagLang)
    -- The link is fixed; only its label is compared with the DB.
    -- Property: TestFunction:3
    -- =====================================================================
    section("checkLabelOfInternLink")
    pT = pr .. '3'
    local link = "http://example.com/link"

    -- Test 9 | DB: empty | wiki label: "test" -> new value
    valueInWiki = "test"
    result = objTest:checkLabelOfInternLink(link, pT, valueInWiki)
    expectEqual(9, result, newValue(plainLink(link, 'test')))

    mw.log(objTest:addPropertyWithLiteral(pT, "test")) -- DB: "test"

    -- Test 10 | DB: "test" | wiki label: "test" -> identical
    valueInWiki = "test"
    result = objTest:checkLabelOfInternLink(link, pT, valueInWiki)
    expectEqual(10, result, equalValue(plainLink(link, 'test')))

    -- Test 11 | DB: "test" | wiki label: "test2" -> different
    valueInWiki = "test2"
    result = objTest:checkLabelOfInternLink(link, pT, valueInWiki)
    expectEqual(11, result, newValueWithTooltip(plainLink(link, 'test2'), 'test'))


    -- =====================================================================
    -- checkIriOfExternLink(labelOfExternLink, propertyOfExternLink, externLinkInWiki)
    -- The label is fixed; the IRI of the link is compared with the DB.
    -- Property: TestFunction:4
    -- =====================================================================
    section("checkIriOfExternLink")
    pT = pr .. '4'

    -- Test 12 | DB: empty | wiki IRI: http://example.com/test -> new value
    -- (printExternLinkInWiki writes a bare "[url label]", without the "plainlinks" span, and the
    -- tooltip text "Currently in DB: ..." is hard-coded in English, not an i18n message)
    valueInWiki = "http://example.com/test"
    result = objTest:checkIriOfExternLink("test", pT, valueInWiki)
    expectEqual(12, result, newValue('[http://example.com/test test]'))

    mw.log(objTest:addPropertyWithIri(pT, "http://example.com/test")) -- DB: <http://example.com/test>

    -- Test 13 | DB: <.../test> | wiki IRI: .../test -> identical
    valueInWiki = "http://example.com/test"
    result = objTest:checkIriOfExternLink("test", pT, valueInWiki)
    expectEqual(13, result, equalValue('[http://example.com/test test]'))

    -- Test 14 | DB: <.../test> | wiki IRI: .../test2 -> different
    valueInWiki = "http://example.com/test2"
    result = objTest:checkIriOfExternLink("test", pT, valueInWiki)
    expectEqual(14, result, newValueWithTooltip('[http://example.com/test2 test]', 'http://example.com/test'))


    -- =====================================================================
    -- checkImage(property, valueInWiki, width, height)
    -- Image URL. Property: TestFunction:5
    -- Note: the image markup is built by hand (renderImageInWikiText), not with mw.html, so it
    -- differs from the other check functions: a space before ">" (empty extra attributes) and
    -- the tooltip attributes in another order. The link label is the URL itself.
    -- The expected strings are therefore written in full here.
    -- =====================================================================
    section("checkImage")
    pT = pr .. '5'

    -- Test 15 | DB: empty | wiki: a Wikimedia Commons file path -> new value.
    -- A commons.wikimedia.org "Special:FilePath/<name>" URL is rewritten as a link to the
    -- file page (https, "File:" page, "%20" replaced by "_"); the label stays the original URL.
    valueInWiki = "http://commons.wikimedia.org/wiki/Special:FilePath/Pope%20Hadrian%20IV.jpg"
    result = objTest:checkImage(pT, valueInWiki)
    expectEqual(15, result,
        '<div class="mw-ext-linkedwiki-new-value" ><span class="plainlinks">[https://commons.wikimedia.org/wiki/File:Pope_Hadrian_IV.jpg#/media/File:Pope_Hadrian_IV.jpg http://commons.wikimedia.org/wiki/Special:FilePath/Pope%20Hadrian%20IV.jpg]</span></div>')

    mw.log(objTest:addPropertyWithIri(pT, "http://example.com/test.png")) -- DB: <http://example.com/test.png>

    -- Test 16 | DB: test.png | wiki: test.png -> identical
    valueInWiki = "http://example.com/test.png"
    result = objTest:checkImage(pT, valueInWiki)
    expectEqual(16, result,
        '<div class="mw-ext-linkedwiki-value-equal" ><span class="plainlinks">[http://example.com/test.png http://example.com/test.png]</span></div>')

    -- Test 17 | DB: test.png | wiki: test2.png -> different
    -- (the tooltip shows the DB value only if it looks like a URL; otherwise it says
    -- "unknown value", see TODO-D)
    valueInWiki = "http://example.com/test2.png"
    result = objTest:checkImage(pT, valueInWiki)
    expectEqual(17, result,
        '<div class="mw-ext-linkedwiki-new-value mw-ext-linkedwiki-tooltip" title="Currently in DB: http://example.com/test.png" data-toggle="tooltip" data-placement="bottom"><span class="plainlinks">[http://example.com/test2.png http://example.com/test2.png]</span></div>')


    -- =====================================================================
    -- checkTitle(property, titlesInWiki, tagLang)
    -- Wiki page titles separated by ";". In the DB, each title is an IRI (the URL
    -- of the page) whose rdfs:label is the title.
    -- Property: TestFunction:6
    -- =====================================================================
    section("checkTitle")
    pT = pr .. '6'

    -- Pages Title1 and Title2 as RDF objects, now bound to database `config`.
    pTObjTemp1 = mw.title.new("Title1"):fullUrl()
    pTObjTemp2 = mw.title.new("Title2"):fullUrl()
    ObjTemp1 = linkedwiki.new(pTObjTemp1, config)
    ObjTemp2 = linkedwiki.new(pTObjTemp2, config)

    --    mw.log(objTest:getConfig())
    --    mw.log(ObjTemp1:getConfig())
    --    mw.log(ObjTemp2:getConfig())

    -- Clean the three subjects.
    mw.log(objTest:removeSubject())
    mw.log(ObjTemp1:removeSubject())
    mw.log(ObjTemp2:removeSubject())

    -- Test 18 | DB: empty | wiki: "" -> nothing printed
    valueInWiki = ""
    result = objTest:checkTitle(pT, valueInWiki)
    expectEqual(18, result, '')

    -- Test 19 | DB: empty | wiki: "Title1;Title2" -> new value (internal wiki links)
    valueInWiki = "Title1;Title2"
    result = objTest:checkTitle(pT, valueInWiki)
    expectEqual(19, result, newValue('[[Title1]], [[Title2]]'))

    -- Test 20 | DB: Title1 | wiki: " Title1;Title2 " (spaces are trimmed)
    -- -> Title2 is new, Title1 is already known (displayed with its DB label)
    --   current -pT-> Title1 page ; Title1 page -rdfs:label-> "Title1"
    valueInWiki = " Title1;Title2 "
    mw.log(objTest:addPropertyWithIri(pT, pTObjTemp1))
    --mw.log(ObjTemp1:addPropertyWithLiteral(rdfs.."label","Title1"))
    mw.log(ObjTemp1:addPropertyString(rdfs .. "label", "Title1"))
    -- mw.log(linkedwiki.getLastQuery())
    result = objTest:checkTitle(pT, valueInWiki)
    expectEqual(20, result,
        newValueWithTooltip('[[Title2]], ' .. plainLink(WIKI_URL .. 'Title1', 'Title1'), 'Title1'))

    -- Test 21 | DB: Title1, Title2 | wiki: "Title1 ; Title2" -> identical
    --   current -pT-> Title2 page ; Title2 page -rdfs:label-> "Title2"
    valueInWiki = "Title1 ; Title2"
    mw.log(objTest:addPropertyWithIri(pT, pTObjTemp2))
    --mw.log(objTest:addPropertyWithLiteral(rdfs.."label","Title2",nil,nil,pTObj2))
    mw.log(ObjTemp2:addPropertyString(rdfs .. "label", "Title2"))
    result = objTest:checkTitle(pT, valueInWiki)
    expectEqual(21, result, equalValue(
        plainLink(WIKI_URL .. 'Title1', 'Title1') .. ', ' .. plainLink(WIKI_URL .. 'Title2', 'Title2')))

    -- Test 22 | DB: Title1, Title2 | wiki: "" -> the DB values are printed as "equal"
    valueInWiki = ""
    result = objTest:checkTitle(pT, valueInWiki)
    expectEqual(22, result, equalValue(
        plainLink(WIKI_URL .. 'Title1', 'Title1') .. ', ' .. plainLink(WIKI_URL .. 'Title2', 'Title2')))


    -- =====================================================================
    -- checkUser(property, usersInWiki)
    -- User names separated by ";". In the DB, each user is the IRI of the page
    -- User:<name> with an rdfs:label, and optionally one or more vcard:email.
    -- Property: TestFunction:7
    -- =====================================================================
    section("checkUser")
    pT = pr .. '7'

    pTObjTemp1 = mw.title.new("User:Firstname Surename1"):fullUrl()
    pTObjTemp2 = mw.title.new("User:Firstname Surename2"):fullUrl()
    ObjTemp1 = linkedwiki.new(pTObjTemp1, config)
    ObjTemp2 = linkedwiki.new(pTObjTemp2, config)

    -- Clean the three subjects.
    mw.log(objTest:removeSubject())
    mw.log(ObjTemp1:removeSubject())
    mw.log(ObjTemp2:removeSubject())

    -- Test 23 | DB: empty | wiki: "" -> nothing printed
    valueInWiki = ""
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(23, result, '')

    -- Test 24 | DB: empty | wiki: "User1" -> new value, link with the user name
    valueInWiki = "User1"
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(24, result, newValue('[[User:User1|User1]]'))

    -- Test 25 | DB: empty | wiki: "User1;User2" -> two new users
    valueInWiki = "User1;User2"
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(25, result, newValue('[[User:User1|User1]], [[User:User2|User2]]'))

    -- Test 26 | DB: User1 | wiki: "" -> the DB user is printed as "equal"
    --   current -pT-> User:Firstname Surename1 ; that page -rdfs:label-> "Firstname Surename1"
    valueInWiki = ""
    mw.log(objTest:addPropertyWithIri(pT, pTObjTemp1))
    mw.log(ObjTemp1:addPropertyWithLiteral(rdfs .. "label", "Firstname Surename1"))
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(26, result, equalValue(
        plainLink(WIKI_URL .. 'User:Firstname_Surename1', 'Firstname Surename1')))

    -- Test 27 | DB: User1 | wiki: "User1; User2" -> User2 is new
    valueInWiki = "Firstname Surename1; Firstname Surename2"
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(27, result, newValueWithTooltip(
        '[[User:Firstname Surename2|Firstname Surename2]], '
            .. plainLink(WIKI_URL .. 'User:Firstname_Surename1', 'Firstname Surename1'),
        'Firstname Surename1'))

    -- Test 28 | DB: User1, User2 | wiki: same list -> identical
    --   current -pT-> User:Firstname Surename2 ; that page -rdfs:label-> "Firstname Surename2"
    valueInWiki = "Firstname Surename1; Firstname Surename2"
    mw.log(objTest:addPropertyWithIri(pT, pTObjTemp2))
    mw.log(ObjTemp2:addPropertyWithLiteral(rdfs .. "label", "Firstname Surename2"))
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(28, result, equalValue(
        plainLink(WIKI_URL .. 'User:Firstname_Surename1', 'Firstname Surename1') .. ', '
            .. plainLink(WIKI_URL .. 'User:Firstname_Surename2', 'Firstname Surename2')))

    -- Test 29 | User2 gets an e-mail in the DB -> an envelope icon appears after User2
    --   User2 page -vcard:email-> mailto:Firstname_Surename2@example.com
    valueInWiki = "Firstname Surename1; Firstname Surename2"
    mw.log(ObjTemp2:addPropertyWithIri("http://www.w3.org/2006/vcard/ns#email", "mailto:Firstname_Surename2@example.com"))
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(29, result, equalValue(
        plainLink(WIKI_URL .. 'User:Firstname_Surename1', 'Firstname Surename1') .. ', '
            .. plainLink(WIKI_URL .. 'User:Firstname_Surename2', 'Firstname Surename2')
            .. mailIcon('Firstname_Surename2@example.com')))

    -- Test 30 | User2 gets a second e-mail -> two envelope icons
    valueInWiki = "Firstname Surename1; Firstname Surename2"
    mw.log(ObjTemp2:addPropertyWithIri("http://www.w3.org/2006/vcard/ns#email", "mailto:Firstname_Surename2Bis@example.com"))
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(30, result, equalValue(
        plainLink(WIKI_URL .. 'User:Firstname_Surename1', 'Firstname Surename1') .. ', '
            .. plainLink(WIKI_URL .. 'User:Firstname_Surename2', 'Firstname Surename2')
            .. mailIcon('Firstname_Surename2@example.com')
            .. mailIcon('Firstname_Surename2Bis@example.com')))

    -- Test 31 | same DB | wiki: "" -> DB values printed as "equal", with both icons
    valueInWiki = ""
    result = objTest:checkUser(pT, valueInWiki)
    expectEqual(31, result, equalValue(
        plainLink(WIKI_URL .. 'User:Firstname_Surename1', 'Firstname Surename1') .. ', '
            .. plainLink(WIKI_URL .. 'User:Firstname_Surename2', 'Firstname Surename2')
            .. mailIcon('Firstname_Surename2@example.com')
            .. mailIcon('Firstname_Surename2Bis@example.com')))


    -- =====================================================================
    -- checkItem(property, itemsInWiki, tagLang)
    -- Wikidata items ("Q1;Q2") or free text. In the DB, each item is the Wikidata
    -- entity IRI with an rdfs:label.
    -- Property: TestFunction:8
    -- =====================================================================
    section("checkItem")
    pT = pr .. '8'

    -- Q1 (Universe) and Q2 (Earth) as RDF objects.
    pTObjTemp1 = wd .. "Q1"
    pTObjTemp2 = wd .. "Q2"
    ObjTemp1 = linkedwiki.new(pTObjTemp1, config)
    ObjTemp2 = linkedwiki.new(pTObjTemp2, config)

    --objTest:setDebug(true)

    -- Clean the three subjects.
    mw.log(objTest:removeSubject())
    mw.log(ObjTemp1:removeSubject())
    mw.log(ObjTemp2:removeSubject())

    -- Test 32 | DB: empty | wiki: "" -> nothing printed
    valueInWiki = ""
    result = objTest:checkItem(pT, valueInWiki)
    expectEqual(32, result, '')

    -- Test 33 | DB: empty | wiki: "Q1 ; Q2 " -> new values, labels read from Wikidata in the
    -- language of the object. (The tooltip is present but the DB value is empty: the item
    -- function always builds a tooltip as soon as the wiki and the DB differ.)
    valueInWiki = "Q1 ; Q2 "
    result = objTest:checkItem(pT, valueInWiki)
    expectEqual(33, result, newValueWithTooltip(
        wikidataItem('Q1', 'Universe') .. ', ' .. wikidataItem('Q2', 'Earth'), ''))

    -- Test 34 | DB: Q1 | wiki: "" -> the DB value is printed as "equal"
    --   current -pT-> Q1 ; Q1 -rdfs:label-> "Universe"
    valueInWiki = ""
    mw.log(objTest:addPropertyWithIri(pT, pTObjTemp1))
    mw.log(ObjTemp1:addPropertyWithLiteral(rdfs .. "label", "Universe"))
    result = objTest:checkItem(pT, valueInWiki)
    expectEqual(34, result, equalValue(wikidataItem('Q1', 'Universe')))

    -- Test 35 | DB: Q1 | wiki: "Q1;Q2" -> Q2 is new
    valueInWiki = "Q1;Q2"
    result = objTest:checkItem(pT, valueInWiki)
    --mw.log(objTest:addPropertyWithIri(pT,pTObjTemp2))
    expectEqual(35, result, newValueWithTooltip(
        wikidataItem('Q1', 'Universe') .. ', ' .. wikidataItem('Q2', 'Earth'), 'Universe'))

    -- Test 36 | DB: Q1, Q2 | wiki: " Q1 ; Q2 " -> identical
    --   current -pT-> Q2 ; Q2 -rdfs:label-> "Earth"
    valueInWiki = " Q1 ; Q2 "
    mw.log(objTest:addPropertyWithIri(pT, pTObjTemp2))
    mw.log(ObjTemp2:addPropertyWithLiteral(rdfs .. "label", "Earth"))
    result = objTest:checkItem(pT, valueInWiki)
    expectEqual(36, result, equalValue(
        wikidataItem('Q1', 'Universe') .. ', ' .. wikidataItem('Q2', 'Earth')))

    -- Test 37 | DB: Q1, Q2 | wiki: "" -> the DB values are printed as "equal"
    valueInWiki = ""
    result = objTest:checkItem(pT, valueInWiki)
    expectEqual(37, result, equalValue(
        wikidataItem('Q1', 'Universe') .. ', ' .. wikidataItem('Q2', 'Earth')))

    -- Test 38 | DB: Q1, Q2 | wiki: "Title3" (free text, not a Q-id)
    -- -> the text is kept as-is and appended after the DB items.
    -- Beware: a value is read as an item id as soon as it CONTAINS a capital "Q"
    -- (the code uses string.match(value, "(Q.*)")), so free text like "Quebec" is not safe.
    valueInWiki = "Title3"
    result = objTest:checkItem(pT, valueInWiki)
    expectEqual(38, result, newValueWithTooltip(
        wikidataItem('Q1', 'Universe') .. ', ' .. wikidataItem('Q2', 'Earth') .. ', Title3',
        'Universe, Earth'))

    -- Test 39 | DB: Q1, Q2 | wiki: "Title3;Title4" -> both free texts are appended
    valueInWiki = "Title3;Title4"
    result = objTest:checkItem(pT, valueInWiki)
    expectEqual(39, result, newValueWithTooltip(
        wikidataItem('Q1', 'Universe') .. ', ' .. wikidataItem('Q2', 'Earth') .. ', Title3, Title4',
        'Universe, Earth'))


    -- =====================================================================
    -- printDateInWiki(dateInWiki, dateInDB, format)
    -- Formats a date with the MediaWiki {{#time:}} format and compares it with
    -- the date from the database. This function does not query the database.
    -- (Equivalent wikitext: {{#time:d M Y|2004-12-06}})
    -- =====================================================================
    section("printDateInWiki")
    local dateFormat = "d M Y" -- e.g. "06 Dec 2004"

    -- Test 40 | wiki date = DB date -> identical
    result = objTest:printDateInWiki("2004-12-06", "2004-12-06", dateFormat)
    expectEqual(40, result, equalValue('06 Dec 2004'))

    -- Test 41 | wiki date != DB date -> different
    result = objTest:printDateInWiki("2004-12-07", "2004-12-06", dateFormat)
    expectEqual(41, result, newValueWithTooltip('07 Dec 2004', '06 Dec 2004'))


    -- =====================================================================
    -- checkDate(property, dateInWiki, format)
    -- Date compared with a xsd:date or xsd:dateTime value from the database.
    -- Properties: http://example.com/date and http://example.com/dateTime
    -- =====================================================================
    section("checkDate")
    local pTDate     = 'http://example.com/date'     -- will hold an xsd:date
    local pTDateTime = 'http://example.com/dateTime' -- will hold an xsd:dateTime

    -- Test 42 | DB: empty | wiki: "" -> nothing printed
    valueInWiki = ""
    result = objTest:checkDate(pTDate, valueInWiki, dateFormat)
    expectEqual(42, result, '')

    -- Test 43 | DB: empty | wiki: "2004-12-06" -> printed formatted, in a plain <div>
    -- (this test also prints the input date in the report)
    valueInWiki = "2004-12-06"
    result = objTest:checkDate(pTDate, valueInWiki, dateFormat)
    html = html .. "BEGIN : " .. newline .. valueInWiki .. newline .. "END" .. newline
    expectEqual(43, result, '<div>06 Dec 2004</div>')

    -- Test 44 | DB: "2004-12-06"^^xsd:date | wiki: "" -> DB date printed in a plain <div>
    valueInWiki = ""
    mw.log(objTest:addProperty(pTDate, "2004-12-06", xsd .. 'date'))
    result = objTest:checkDate(pTDate, valueInWiki, dateFormat)
    expectEqual(44, result, '<div>06 Dec 2004</div>')

    -- Test 45 | DB: 2004-12-06 (xsd:date) | wiki: "2004-12-06" -> identical
    valueInWiki = "2004-12-06"
    result = objTest:checkDate(pTDate, valueInWiki, dateFormat)
    expectEqual(45, result, equalValue('06 Dec 2004'))

    -- Test 46 | DB: "2004-12-06T00:00:00Z"^^xsd:dateTime | wiki: "2004-12-06" -> identical
    -- (dates are compared through their Unix timestamps, so a date and a dateTime at
    -- midnight UTC are equal)
    mw.log(objTest:addProperty(pTDateTime, "2004-12-06T00:00:00Z", xsd .. 'dateTime'))
    result = objTest:checkDate(pTDateTime, valueInWiki, dateFormat)
    expectEqual(46, result, equalValue('06 Dec 2004'))

    -- Test 47 | DB: 2004-12-06T00:00:00Z (xsd:dateTime) | wiki: "" -> DB date in a plain <div>
    valueInWiki = ""
    result = objTest:checkDate(pTDateTime, valueInWiki, dateFormat)
    expectEqual(47, result, '<div>06 Dec 2004</div>')

    -- Test 48 | DB: 2004-12-06 (xsd:date) | wiki: "2004-12-07" -> different
    valueInWiki = "2004-12-07"
    result = objTest:checkDate(pTDate, valueInWiki, dateFormat)
    expectEqual(48, result, newValueWithTooltip('07 Dec 2004', '06 Dec 2004'))


    -- ---------------------------------------------------------------------
    -- checkDate against Wikidata (read-only, remote database)
    -- Item Q132845, property P569 (date of birth), with language tag "fr".
    -- ---------------------------------------------------------------------
    local idConfigWikidata = 'http://www.wikidata.org'
    local taglang = 'fr'
    local iriWikidata = wd .. "Q132845"
    local objWikidata = linkedwiki.new(iriWikidata, idConfigWikidata, taglang)

    -- Test 49 | DB (Wikidata): a value that is not a date | wiki: "1100-1-1"
    -- -> the wiki date is accepted and formatted; as the DB value cannot be read as a date
    -- the tooltip says "not a date" (message linkedwiki-lua-tooltip-db-currently-date-wrong).
    -- This depends on what Wikidata currently holds for Q132845/P569.
    result = objWikidata:checkDate(wdt .. "P569", "1100-1-1", dateFormat)
    mw.log(result)
    expectEqual(49, result, newValueWithTooltip('01 Jan 1100', 'not a date'))

    -- Test 50 | wiki: "" (empty) while Wikidata holds a non-date value -> the DB value is
    -- sent to {{#time:}} and the parser error message is printed.
    -- Only the beginning of the message is compared (the end contains the DB value).
    objWikidata = linkedwiki.new(iriWikidata, idConfigWikidata, taglang)
    result = objWikidata:checkDate(wdt .. "P569", "", dateFormat)
    expectStartsWith(50, result,
        '<div>Error, it is not a date/datetime (example \'2021-11-20\' or \'2021-10-20T14:14:52+00:00\')')

    -- Test 51 | wiki: "Truc" (not a date: timeStamp() returns nil) -> error message
    -- containing the bad value, in a plain <div>
    objWikidata = linkedwiki.new(iriWikidata, idConfigWikidata, taglang)
    result = objWikidata:checkDate(wdt .. "P569", "Truc", dateFormat)
    expectEqual(51, result,
        '<div>Error, it is not a date (example \'2021-11-20\'): Truc</div>')

    -- ---------------------------------------------------------------------
    -- addProperty with an invalid date must raise an error.
    -- pcall returns (false, errorMessage); the error message is what we compare.
    -- ---------------------------------------------------------------------

    -- Test 52 | xsd:date with an invalid value -> error raised by the PHP side and
    -- re-thrown by linkedwiki.checkResult
    local ok52, err52 = pcall(function()
        objTest:addProperty(pTDate, "2004-TRUC-06", xsd .. 'date')
    end)
    expectEqual(52, err52,
        'Error, it is not a date with the type xsd:date (example \'2021-11-20\'): 2004-TRUC-06')

    -- Test 53 | xsd:dateTime with an invalid value -> error
    local ok53, err53 = pcall(function()
        objTest:addProperty(pTDateTime, "2004-12-06TTRUC:00:00Z", xsd .. 'dateTime')
    end)
    expectEqual(53, err53,
        'Error, it is not a date with the type xsd:datetime (example \'2021-10-20T14:14:52+00:00\'): 2004-12-06TTRUC:00:00Z')


    -- =====================================================================
    -- MISSING TESTS (not implemented yet)
    -- Each block below is a test to write for a function or a branch of linkedwiki.lua
    -- that no test calls. Remove the "-- " prefix of a block to enable it (and give it
    -- a free number). "Expected" values come from reading the code of linkedwiki.lua;
    -- values marked "to confirm" must be checked on a real wiki.
    -- Each block creates its own data (earlier tests clean the subject several times), on
    -- the subject of objTest. They must run before the last objTest:removeSubject() below.
    -- =====================================================================

    -- TODO-A checkLink (deprecated): same output as checkLabelOfInternLink (tests 9 to 11)
    --     pT = pr .. '3Link'
    --     result = objTest:checkLink(link, pT, "test")
    --     expectEqual("TODO-A1", result, newValue(plainLink(link, 'test')))
    --     mw.log(objTest:addPropertyWithLiteral(pT, "test"))
    --     result = objTest:checkLink(link, pT, "test")
    --     expectEqual("TODO-A2", result, equalValue(plainLink(link, 'test')))

    -- TODO-B checkExternLink (deprecated): like checkIriOfExternLink (tests 12 to 14), but the
    --   IRI is read as a STRING of the DB (getString), so it must be written with addPropertyString.
    --     pT = pr .. '4Extern'
    --     result = objTest:checkExternLink("test", pT, "http://example.com/test")
    --     expectEqual("TODO-B1", result, newValue('[http://example.com/test test]'))
    --     mw.log(objTest:addPropertyString(pT, "http://example.com/test"))
    --     result = objTest:checkExternLink("test", pT, "http://example.com/test")
    --     expectEqual("TODO-B2", result, equalValue('[http://example.com/test test]'))

    -- TODO-C checkValue when the wiki value is empty
    --     pT = pr .. 'C'
    --     mw.log(objTest:addPropertyWithLiteral(pT, 1))
    --     expectEqual("TODO-C1", objTest:checkValue(pT, ""), '<div>1</div>')            -- the DB value, without class
    --     expectEqual("TODO-C2", objTest:checkValue(pr .. 'None', ""), '<div></div>')   -- both empty: an empty <div> (to confirm)

    -- TODO-D checkImage: the other branches
    --     pT = pr .. 'D'
    --     mw.log(objTest:addPropertyWithIri(pT, "http://example.com/test.png"))
    --     -- wiki empty -> the DB image is printed, with an empty class
    --     expectEqual("TODO-D1", objTest:checkImage(pT, ""),
    --         '<div class="" ><span class="plainlinks">[http://example.com/test.png http://example.com/test.png]</span></div>')
    --     -- both empty -> nothing
    --     expectEqual("TODO-D2", objTest:checkImage(pr .. 'NoImage', ""), '')
    --     -- DB value that is not a URL -> the tooltip says "unknown value" instead of the DB value
    --     mw.log(objTest:addPropertyString(pr .. 'DLiteral', "not an url"))
    --     expectStartsWith("TODO-D3", objTest:checkImage(pr .. 'DLiteral', "http://example.com/new.png"),
    --         '<div class="mw-ext-linkedwiki-new-value mw-ext-linkedwiki-tooltip" title="')  -- message text: to confirm

    -- TODO-E renderImageInWikiText(linkImage, srcImage, tooltipTitle, divClasses)
    --     expectEqual("TODO-E1", objTest:renderImageInWikiText("http://example.com/a.png", "http://example.com/a.png", nil, "cls"),
    --         '<div class="cls" ><span class="plainlinks">[http://example.com/a.png http://example.com/a.png]</span></div>')
    --     expectEqual("TODO-E2", objTest:renderImageInWikiText("http://example.com/a.png", "http://example.com/a.png", "tip", "cls"),
    --         '<div class="cls mw-ext-linkedwiki-tooltip" title="tip" data-toggle="tooltip" data-placement="bottom"><span class="plainlinks">[http://example.com/a.png http://example.com/a.png]</span></div>')

    -- TODO-F checkString: the language tag really selects the value
    --     pT = pr .. 'F'
    --     mw.log(objTest:addPropertyString(pT, "test"))          -- default language (en)
    --     mw.log(objTest:addPropertyString(pT, "testfr", "fr"))
    --     expectEqual("TODO-F1", objTest:checkString(pT, "testfr", "fr"), equalValue('testfr'))
    --     expectEqual("TODO-F2", objTest:checkString(pT, "testfr"), newValueWithTooltip('testfr', 'test'))

    -- TODO-G checkTitle: the page is in the DB but with ANOTHER label than the title typed in the wiki
    --   -> the title is listed as new, and the DB label is shown in the link and in the tooltip.
    --     pT = pr .. 'G'
    --     local pageG = mw.title.new("TitleG"):fullUrl()
    --     local objG = linkedwiki.new(pageG, config)
    --     mw.log(objG:removeSubject())
    --     mw.log(objTest:addPropertyWithIri(pT, pageG))
    --     mw.log(objG:addPropertyString(rdfs .. "label", "Label in DB"))
    --     expectEqual("TODO-G", objTest:checkTitle(pT, "TitleG"),
    --         newValueWithTooltip('[[TitleG]], ' .. plainLink(WIKI_URL .. 'TitleG', 'Label in DB'), 'Label in DB'))
    --     mw.log(objG:removeSubject())

    -- TODO-H checkItem in another language.
    --   Quirk: the language of an item typed in the wiki is the language of the OBJECT
    --   (the 3rd argument tagLang of checkItem is only used for the labels read in the DB).
    --   So use an object created with the language "fr". The link also uses "frwiki".
    --     local objFr = linkedwiki.new(subject, config, "fr")
    --     expectEqual("TODO-H", objFr:checkItem(pr .. 'H', "Q1"), newValueWithTooltip(
    --         plainLink('https://www.wikidata.org/wiki/Special:GoToLinkedPage/frwiki/Q1', 'Univers')   -- label: to confirm
    --         .. '<span class="plainlinks"><small>([http://www.wikidata.org/entity/Q1 Q1])</small></span>', ''))

    -- TODO-I checkDate when the wiki date is valid and the DB holds a blank node / unknown value
    --   (a DB value of the form "t123"): tooltip "unknown date" (message linkedwiki-lua-tooltip-db-currently-date-unknown):
    --     result = objTest:printDateInWiki("2004-12-06", "t123", dateFormat)
    --     expectStartsWith("TODO-I1", result, '<div class="mw-ext-linkedwiki-new-value mw-ext-linkedwiki-tooltip"')
    --     -- wiki date empty + DB blank node -> the date error message, in a plain <div>
    --     result = objTest:printDateInWiki("", "t123", dateFormat)
    --     expectStartsWith("TODO-I2", result, '<div>Error, it is not a date')  -- to confirm
    --     -- both empty -> nothing
    --     expectEqual("TODO-I3", objTest:printDateInWiki("", "", dateFormat), '')

    -- TODO-J printDateInWiki: a date typed with a one-digit day is still read as a date
    --     expectEqual("TODO-J", objTest:printDateInWiki("2004-12-6", "2004-12-06", dateFormat), equalValue('06 Dec 2004'))

    -- TODO-K checkItem: DB value whose label is different from the Wikidata label
    --   (e.g. DB label "Cosmos" for Q1): Q1 must appear as a new value with the Wikidata label
    --   and the tooltip must show "Cosmos".

    -- TODO-L getValue / getString / query / loadData of the object, and the isolation of several
    --   objects (config, language): see the TODO-F to TODO-J of the test30 module.

    -- TODO-M getMaintenanceCategory(): "" while every check function found equal values,
    --   "[[Category:Check data]]" after the first difference.
    --   Quirk: the function reads getValue(rdfs:label, currentIRI) but Linkedwiki:getValue ignores
    --   its 2nd argument, so it reads the label of the object's own subject (result not used).
    --     mw.log(objTest:addPropertyWithLiteral(pr .. 'M', 1))
    --     local objFresh = linkedwiki.new(subject, config)
    --     objFresh:checkValue(pr .. 'M', "1")  -- equal to the DB
    --     expectEqual("TODO-M1", objFresh:getMaintenanceCategory(), '')
    --     objFresh:checkValue(pr .. 'M', "2")  -- different from the DB
    --     expectEqual("TODO-M2", objFresh:getMaintenanceCategory(), '[[Category:Check data]]')

    -- ---------------------------------------------------------------------
    -- End: log the last SPARQL query (debug), clean the test subject.
    -- ---------------------------------------------------------------------
    mw.log(linkedwiki.getLastQuery())
    mw.log(objTest:removeSubject())

    --return html
    -- The report is escaped and wrapped in <pre> so that the page shows it as raw text.
    return "<pre>" .. mw.text.nowiki(mw.text.encode(html)) .. "</pre>"

end

return p
