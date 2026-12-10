"""Run the kit's tests outside the game: python tests/run.py [name ...]

Each tests/test_*.lua runs in a fresh Lua 5.4 (lupa) with tests/mock.lua as a fake UE4SS, inside a temporary
folder laid out like the game's Win64 folder (ue4ss/Mods/<mod>/, the kit in ue4ss/Mods/shared). Needs: pip install lupa
"""
import glob, os, shutil, sys, tempfile, traceback
from lupa import lua54 as lupa  # the game runs Lua 5.4

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# MISERY_KIT_SHARED=<folder> tests another copy of the kit (an older version, the installed one) with these tests
SHARED = os.environ.get("MISERY_KIT_SHARED") or os.path.join(ROOT, "kit", "Mods", "shared")


def run_one(path):
    work = tempfile.mkdtemp(prefix="misery_kit_test_")
    old = os.getcwd()
    try:
        for m in ("TestMod", "MyMod", "VisitCounter", "HeadingKey", "MiseryMenu"):
            os.makedirs(os.path.join(work, "ue4ss", "Mods", m))
        # the kit sits where the game has it and is loaded by the same relative path
        shutil.copytree(SHARED, os.path.join(work, "ue4ss", "Mods", "shared"))
        os.chdir(work)
        L = lupa.LuaRuntime(unpack_returned_tuples=True)
        L.execute(open(os.path.join(ROOT, "tests", "mock.lua"), encoding="utf-8").read())
        L.execute('package.path = "ue4ss/Mods/shared/?.lua;" .. package.path; KIT_ROOT = "%s"' % ROOT.replace("\\", "/"))
        code = open(path, encoding="utf-8").read()
        L.globals().TEST_CODE = code
        L.execute("local f = assert(load(TEST_CODE, '@%s')); f()" % os.path.basename(path))
        return True, None
    except Exception:
        return False, traceback.format_exc(limit=1)
    finally:
        os.chdir(old)
        shutil.rmtree(work, ignore_errors=True)


def main():
    files = sorted(glob.glob(os.path.join(ROOT, "tests", "test_*.lua")))
    if len(sys.argv) > 1:
        files = [f for f in files if any(a in os.path.basename(f) for a in sys.argv[1:])]
    failed = 0
    for f in files:
        ok, err = run_one(f)
        print(("ok    " if ok else "FAIL  ") + os.path.basename(f))
        if not ok:
            failed += 1
            print("      " + err.strip().replace("\n", "\n      "))
    print("%d passed, %d failed" % (len(files) - failed, failed))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
