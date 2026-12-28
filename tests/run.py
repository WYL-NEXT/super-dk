"""Runs the addon's tests in real Lua 5.1, the version WoW 3.3.5a uses.

    pip install lupa
    python tests/run.py
"""
import pathlib
import sys
import unittest

from lupa.lua51 import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADDON = ROOT / "SuperDK"
TESTS = ROOT / "tests"

HARNESS = """
local results = { passed = 0, failed = {} }
function eq(got, want)
    if got ~= want then error("expected " .. tostring(want) .. ", got " .. tostring(got), 2) end
end
function ne(got, unwanted)
    if got == unwanted then error("did not expect " .. tostring(unwanted), 2) end
end
function near(got, want)
    if type(got) ~= "number" or not (math.abs(got - want) <= 0.01) then -- NaN fails too
        error("expected about " .. tostring(want) .. ", got " .. tostring(got), 2)
    end
end
function test(name, fn)
    local ok, err = xpcall(fn, function(e) return tostring(e) end)
    if ok then results.passed = results.passed + 1
    else results.failed[#results.failed + 1] = name .. "\\n      " .. err end
end
-- WoW ships the bit library; plain Lua 5.1 does not.
bit = { band = function(a, b)
    local r, p = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + p end
        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
    end
    return r
end }
return results
"""


def load(lua, path):
    chunk = lua.eval("function(src, name) local f, e = loadstring(src, name); if not f then error(e, 0) end; return f() end")
    chunk(path.read_text(encoding="utf-8"), "@" + path.name)


def run(test_file, sources):
    lua = LuaRuntime(unpack_returned_tuples=True)
    results = lua.execute(HARNESS)
    lua.globals().ADDON_DIR = str(ADDON).replace("\\", "/")
    try:
        for source in sources:
            load(lua, (TESTS if source.startswith("sim/") else ADDON) / source)
        load(lua, TESTS / test_file)
    except Exception as error:  # a file that does not load is a failure too
        print(f"ERROR {test_file}: {error}")
        return 1
    failed = list(results.failed.values())
    print(f"{test_file}: {results.passed} passed, {len(failed)} failed")
    for line in failed:
        print("  FAIL", line)
    return len(failed)


def run_python(test_file):
    sys.path.insert(0, str(TESTS))
    suite = unittest.defaultTestLoader.loadTestsFromName(test_file[: -len(".py")])
    result = unittest.TestResult()
    suite.run(result)
    failed = result.failures + result.errors
    tests = {getattr(case, "test_case", case) for case, _ in failed}  # several parts of one test can fail
    print(f"{test_file}: {result.testsRun - len(tests)} passed, {len(tests)} failed")
    for case, trace in failed:
        print("  FAIL", case, "\n     ", trace.strip().splitlines()[-1])
    return len(failed)


SUITES = {
    "engine_test.lua": ["Engine.lua", "Unholy.lua", "Frost.lua"],
    "frost_test.lua": ["Engine.lua", "Unholy.lua", "Frost.lua"],
    "enemies_test.lua": ["Enemies.lua"],
    "addon_test.lua": [],  # loads every file itself, in .toc order
    "sim_test.lua": [
        "Engine.lua", "Unholy.lua", "Frost.lua", "State.lua",
        "sim/characters.lua", "sim/fight.lua", "sim/damage.lua", "sim/addon.lua", "sim/wowsims.lua",
    ],
    "dps_test.py": [],  # Python, for dps.py
}

if __name__ == "__main__":
    wanted = sys.argv[1:] or [name for name in SUITES if (TESTS / name).exists()]
    failures = [run_python(name) if name.endswith(".py") else run(name, SUITES[name]) for name in wanted]
    sys.exit(1 if sum(failures) else 0)
