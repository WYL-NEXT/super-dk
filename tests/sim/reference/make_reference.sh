# Makes the raw results behind wowsims.json. Only needed to add a character or a fight.
# From this folder, in Git Bash (writes to ./out):
#   mkdir -p out && MSYS_NO_PATHCONV=1 docker run --rm --cpus 8 -v "$(pwd -W):/job:ro" -v "$(pwd -W)/out:/out" golang:1.23 bash /job/make_reference.sh
#   python make_reference_compact.py out wowsims.json
set -e
apt-get update -qq && apt-get install -y -qq protobuf-compiler >/dev/null
git clone -q --depth 1 https://github.com/wowsims/wotlk.git /wotlk && cd /wotlk
git fetch -q --depth 1 origin 563e4a08cb15729f1fdcbcf68e6d68224553bfef && git checkout -q 563e4a08cb15729f1fdcbcf68e6d68224553bfef
go install google.golang.org/protobuf/cmd/protoc-gen-go
protoc -I=./proto --go_out=./sim/core ./proto/*.proto
cp /job/make_reference_test.go sim/deathknight/dps/zz_superdk_test.go
go test --tags=with_db -count=1 -timeout 60m -v -run 'TestSuperDK$' ./sim/deathknight/dps/
