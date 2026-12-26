-- @copyright (c) 2021 Bordercloud.com
-- @author Karima Rafes <karima.rafes@bordercloud.com>
-- @link https://www.mediawiki.org/wiki/Extension:LinkedWiki
-- @license CC-BY-SA-4.0

--[[
=============================================================================
 Tests of the OBJECT Lua API of LinkedWiki: the state of linkedwiki.new()
 (subject, config, language, debug)
=============================================================================

HOW IT WORKS
  * The module is called from a wiki page with {{#invoke:<module name>|tests}}.
  * Each test calls one method of an object created by linkedwiki.new(), then prints:
        <n> RESULT BEGIN :
        <actual value>
        END
        RESULT : OK | KO
  * If a "KO" appears anywhere in the output page, at least one test failed.
    The number <n> is the first argument of the matching expectXxx(<n>, ...) call below.
  * This module does not need the argument `f` of p.tests(): it can be run from the
    debug console with just  mw.log(p.tests())

THE OBJECT
  linkedwiki.new(subject, config, tagLang, debug) creates an object that remembers:
    subject   IRI of the RDF subject the object works on
    config    dataset / database (nil -> the default config of the wiki)
    tagLang   language tag     (nil -> the default language of the wiki, "en")
    debug     debug flag       (nil -> the global debug flag of the extension)
  Before each database call, the object copies this state to the PHP side
  (Linkedwiki:initConfig()). Two objects with different config / language can
  therefore be used one after the other without interfering.
  The getters never return nil: getConfig() falls back to the default config,
  getLang() to the default language, isDebug() to the global debug flag.

FUNCTIONS OF THE OBJECT AND THEIR COVERAGE
  Tested here
    getSubject()    getConfig()    getLang()    isDebug()    setDebug(bool)
  Tested in the test31 module (database reads/writes and check* functions)
    addProperty / addPropertyString / addPropertyWithLiteral / addPropertyWithIri
    removeSubject / checkValue / checkString / checkItem / checkImage / checkDate
    checkTitle / checkUser / checkLabelOfInternLink / checkIriOfExternLink / printDateInWiki
  NOT tested yet -> see the "TODO" blocks at the end of p.tests()
    setSubject, setConfig, setLang, getLastQuery, getValue, getString, query, loadData,
    getMaintenanceCategory, the 4th argument of new() (debug), isolation of two objects.

DEBUG CONSOLE (Scribunto debug console on the module page)

    mw.log(p.tests() )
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

-- "OK" if the Lua PATTERN `litteral` is found in `query`. (Not used by the tests below.)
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

-- "OK" if both values exist and are equal as numbers. (Not used by the tests below.)
function p.checkNumber(val1, val2)
    if val1 == nil or val2 == nil then
        return "KO"
    end
    if tonumber(val1) == tonumber(val2) then
        return "OK"
    end
    return "KO"
end

-- "OK" if both values exist and are strictly equal (use it for booleans).
function p.checkBool(val1, val2)
    if val1 == nil or val2 == nil then
        return "KO"
    end
    if val1 == val2 then
        return "OK"
    end
    return "KO"
end


-- ===========================================================================
-- Main test function
-- ===========================================================================

function p.tests(f)
    local linkedwiki = require 'linkedwiki'

    -- ---------------------------------------------------------------------
    -- Test environment
    -- ---------------------------------------------------------------------
    local wd = "http://www.wikidata.org/entity/"
    local subject1 = wd .. "Q1" -- Universe
    local subject2 = wd .. "Q2" -- Earth

    -- The default config of the wiki ($wgSPARQLServiceByDefault) must be this one.
    local configTest = 'http://database-test1.localdomain/data'
    -- Another config, used to check that an explicit config replaces the default one.
    local configWikidata = "http://www.wikidata.org"

    -- ---------------------------------------------------------------------
    -- Report building
    -- ---------------------------------------------------------------------
    local html = ""

    -- Starts a new group of tests (separator line + title).
    local function section(title)
        html = html .. SEPARATOR .. newline
        html = html .. "TEST : " .. title .. newline
    end

    -- Prints the actual value, then OK/KO against `expected` (strings).
    local function expectEqual(id, actual, expected)
        html = html .. id .. " RESULT BEGIN : " .. newline .. actual .. newline .. "END" .. newline
        html = html .. "RESULT : " .. p.checkString(actual, expected) .. newline
    end

    -- Same for a boolean (tostring() is needed to print it).
    local function expectBool(id, actual, expected)
        html = html .. id .. " RESULT BEGIN : " .. newline .. tostring(actual) .. newline .. "END" .. newline
        html = html .. "RESULT : " .. p.checkBool(actual, expected) .. newline
    end

    -- ---------------------------------------------------------------------
    -- The four objects under test
    -- ---------------------------------------------------------------------
    -- Default config + default language ("en")
    local objTest = linkedwiki.new(subject2)

    -- Default config + language "fr"
    local objTestFr = linkedwiki.new(subject2, nil, "fr")

    -- Another config (Wikidata) + default language ("en")
    local ObjWikidata = linkedwiki.new(subject1, configWikidata)

    -- Another config (Wikidata) + language "fr"
    local ObjWikidataFr = linkedwiki.new(subject1, configWikidata, "fr")


    -- =====================================================================
    -- getSubject()
    -- =====================================================================
    section("Subject")

    -- Test 1 | the subject given to new()
    expectEqual(1, objTest:getSubject(), subject2)
    -- Test 2
    expectEqual(2, ObjWikidata:getSubject(), subject1)


    -- =====================================================================
    -- getConfig()
    -- No config (nil) -> default config of the wiki; explicit config -> that config.
    -- The language does not change the config.
    -- =====================================================================
    section("Config")

    -- Test 3 | no config -> default config
    expectEqual(3, objTest:getConfig(), configTest)
    -- Test 4 | explicit config
    expectEqual(4, ObjWikidata:getConfig(), configWikidata)
    -- Test 5 | no config, language "fr" -> default config
    expectEqual(5, objTestFr:getConfig(), configTest)
    -- Test 6 | explicit config, language "fr"
    expectEqual(6, ObjWikidataFr:getConfig(), configWikidata)


    -- =====================================================================
    -- getLang()
    -- No language (nil) -> default language "en"; explicit language -> that language.
    -- The config does not change the language.
    -- =====================================================================
    section("lang")

    -- Test 7 | no language -> default language
    expectEqual(7, objTest:getLang(), "en")
    -- Test 8 | no language, explicit config -> default language
    expectEqual(8, ObjWikidata:getLang(), "en")
    -- Test 9 | explicit language
    expectEqual(9, objTestFr:getLang(), "fr")
    -- Test 10 | explicit language and config
    expectEqual(10, ObjWikidataFr:getLang(), "fr")


    -- =====================================================================
    -- isDebug() / setDebug(bool)
    -- Without a debug flag on the object, isDebug() returns the global flag
    -- (false by default). setDebug() only changes the debug flag of ONE object.
    -- =====================================================================
    section("debug")

    -- Test 11 | default: no debug
    expectBool(11, objTest:isDebug(), false)
    -- Test 12
    expectBool(12, ObjWikidata:isDebug(), false)

    -- Debug is switched on for objTestFr only.
    -- (the return value of setDebug is not used)
    local resultSetDebug = objTestFr:setDebug(true)

    -- Test 13 | the other objects are not affected, even the one with the same subject
    expectBool(13, objTest:isDebug(), false)
    -- Test 14
    expectBool(14, ObjWikidata:isDebug(), false)


    -- =====================================================================
    -- MISSING TESTS (not implemented yet)
    -- Each block below is a test to write for a method of the object that no test
    -- of the three modules calls (or only partly). Remove the "-- " prefix of a block
    -- to enable it (and give it a free number). "Expected" values come from reading the
    -- code of linkedwiki.lua; values marked "to confirm" must be checked on a real wiki.
    -- =====================================================================

    -- TODO-A isDebug() must be true on the object whose debug flag was set (test 13-14
    --   only check the OTHER objects).
    --     expectBool("TODO-A1", objTestFr:isDebug(), true)
    --     objTestFr:setDebug(false)
    --     expectBool("TODO-A2", objTestFr:isDebug(), false)   -- falls back to the global flag

    -- TODO-B 4th argument of new(): initial debug flag
    --     local objDebug = linkedwiki.new(subject2, nil, nil, true)
    --     expectBool("TODO-B", objDebug:isDebug(), true)

    -- TODO-C setSubject / getSubject
    --     objTest:setSubject(subject1)
    --     expectEqual("TODO-C", objTest:getSubject(), subject1)
    --     objTest:setSubject(subject2)  -- restore

    -- TODO-D setConfig: an empty value restores the default config
    --     objTest:setConfig(configWikidata)
    --     expectEqual("TODO-D1", objTest:getConfig(), configWikidata)
    --     objTest:setConfig('')
    --     expectEqual("TODO-D2", objTest:getConfig(), configTest)

    -- TODO-E setLang: an empty value restores the default language
    --     objTest:setLang("fr")
    --     expectEqual("TODO-E1", objTest:getLang(), "fr")
    --     objTest:setLang('')
    --     expectEqual("TODO-E2", objTest:getLang(), linkedwiki.getLang())

    -- TODO-F isolation of two objects: every call re-sends the config / language of its own
    --   object (initConfig), whatever the object used just before.
    --   The labels of Q1 come from Wikidata (see also the checkItem tests of test31).
    --     local rdfsLabel = 'http://www.w3.org/2000/01/rdf-schema#label'
    --     expectEqual("TODO-F1", ObjWikidata:getString(rdfsLabel), "Universe")
    --     expectEqual("TODO-F2", ObjWikidataFr:getString(rdfsLabel), "Univers")   -- to confirm
    --     expectEqual("TODO-F3", ObjWikidata:getString(rdfsLabel, "fr"), "Univers") -- explicit tagLang wins
    --     expectEqual("TODO-F4", linkedwiki.new(subject1, configTest):getString(rdfsLabel) or "", "")

    -- TODO-G getValue / getString on an object (reads of what was written with the object)
    --     local objRw = linkedwiki.new(linkedwiki.getCurrentIRI() .. "Object", configTest)
    --     objRw:removeSubject()
    --     objRw:addPropertyString('http://database-test/ObjectProp:1', "text", "fr")
    --     expectEqual("TODO-G1", objRw:getString('http://database-test/ObjectProp:1', "fr"), "text")
    --     expectEqual("TODO-G2", objRw:getValue('http://database-test/ObjectProp:1'), "text")
    --     objRw:removeSubject()

    -- TODO-H getLastQuery on an object returns the same query as linkedwiki.getLastQuery()
    --     expectEqual("TODO-H", objTest:getLastQuery(), linkedwiki.getLastQuery())

    -- TODO-I query(q) on an object (free SPARQL query sent to the config of the object)
    --     local rows = ObjWikidata:query('SELECT ?l WHERE { <' .. subject1 .. '> <http://www.w3.org/2000/01/rdf-schema#label> ?l } LIMIT 1')
    --     -- check the shape of `rows` once known (to confirm)

    -- TODO-J loadData(titles) on an object (loads the RDF data of wiki pages into the DB;
    --   input and expected triples to confirm on the PHP side).

    -- TODO-K getMaintenanceCategory(): "[[Category:Check data]]" once a check* function found a
    --   difference between the wiki and the DB, "" otherwise.
    --   (Written in the test31 module, where the check* functions are used: see its TODO-M.)


    --return html
    -- The report is escaped and wrapped in <pre> so that the page shows it as raw text.
    return "<pre>" .. mw.text.nowiki(mw.text.encode(html)) .. "</pre>"
end

return p