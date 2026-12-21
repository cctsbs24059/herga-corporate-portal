import hashlib,json,sys
from pathlib import Path
a,w=map(Path,sys.argv[1:]);m=json.loads((a/"script/herga_ci/source_contract.json").read_text())
for p,d in {**m["source_fingerprints"],**m["shared_non_system_tests"]}.items():
    f=a/p
    assert f.is_file() and not f.is_symlink() and f.resolve().is_relative_to(a) and hashlib.sha256(f.read_bytes()).hexdigest()==d, "CI source contract differs: "+p
assert all(not (a/p).exists() for p in m["private_test_files_excluded"])
assert len(m["shared_non_system_tests"])==95
(w/"private_guard_source_contract.json").write_text(json.dumps(m["private_guard_source_contract"],indent=2)+"\n")
print("CI source and 95 shared tests verified; original guard contract preserved.")
