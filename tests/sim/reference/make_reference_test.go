package dps

import (
	"fmt"
	"math"
	"os"
	"strings"
	"testing"

	"github.com/wowsims/wotlk/sim/core"
	"github.com/wowsims/wotlk/sim/core/proto"
	"google.golang.org/protobuf/encoding/protojson"
)

const ui = "../../../ui/deathknight"

func rot(file string, replace ...string) *proto.APLRotation {
	data, err := os.ReadFile(ui + "/apls/" + file + ".apl.json")
	if err != nil {
		panic(err)
	}
	s := string(data)
	for i := 0; i+1 < len(replace); i += 2 {
		if !strings.Contains(s, replace[i]) {
			panic("not found in " + file + ": " + replace[i])
		}
		s = strings.Replace(s, replace[i], replace[i+1], 1)
	}
	return core.APLRotationFromJsonString(s)
}

func raid(gear, talents string, glyphs *proto.Glyphs, r *proto.APLRotation) *proto.Raid {
	p := core.WithSpec(&proto.Player{
		Class: proto.Class_ClassDeathknight, Race: proto.Race_RaceOrc,
		Equipment: core.GetGearSet(ui+"/gear_sets", gear).GearSet,
		Consumes:  FullConsumes, Buffs: core.FullIndividualBuffs,
		TalentsString: talents, Glyphs: glyphs,
		Profession1: proto.Profession_Engineering, Rotation: r,
		DistanceFromTarget: 30, ReactionTimeMs: 150, ChannelClipDelayMs: 50,
	}, PlayerOptionsUnholy)
	return core.SinglePlayerRaidProto(p, core.FullPartyBuffs, core.FullRaidBuffs, core.FullDebuffs)
}

func encounter(length, variation float64, targets int) *proto.Encounter {
	e := core.MakeSingleTargetEncounter(variation)
	e.Duration = length
	for len(e.Targets) < targets {
		e.Targets = append(e.Targets, core.NewDefaultTarget())
	}
	return e
}

func play(t *testing.T, name string, r *proto.Raid, e *proto.Encounter, n int32, save bool) float64 {
	res := core.RunRaidSim(&proto.RaidSimRequest{Raid: r, Encounter: e,
		SimOptions: &proto.SimOptions{Iterations: n, IsTest: true, RandomSeed: 101}})
	if res.ErrorResult != "" {
		t.Fatalf("%s: %s", name, res.ErrorResult)
	}
	d := res.RaidMetrics.Dps
	fmt.Printf("RESULT %-52s %9.1f  +- %.1f\n", name, d.Avg, 1.96*d.Stdev/math.Sqrt(float64(n)))
	if save {
		b, err := protojson.Marshal(res)
		if err == nil {
			err = os.WriteFile("/out/"+name+".json", b, 0644)
		}
		if err != nil {
			t.Fatal(err)
		}
	}
	return d.Avg
}

func stats(t *testing.T, name string, r *proto.Raid) {
	b, err := protojson.Marshal(core.ComputeStats(&proto.ComputeStatsRequest{Raid: r}))
	if err == nil {
		err = os.WriteFile("/out/"+name+".stats.json", b, 0644)
	}
	if err != nil {
		t.Fatal(err)
	}
}

var glyphs2H = &proto.Glyphs{
	Major1: int32(proto.DeathknightMajorGlyph_GlyphOfTheGhoul),
	Major2: int32(proto.DeathknightMajorGlyph_GlyphOfIcyTouch),
	Major3: int32(proto.DeathknightMajorGlyph_GlyphOfDarkDeath),
}

const uh2H = "2302003350032052000150013133151"

func withReaping(minus map[int]int) string {
	b := []byte(uh2H)
	b[18] = '3'
	for i, m := range minus {
		b[i] -= byte(m)
	}
	return "-320050500002-" + string(b)
}

func TestSuperDK(t *testing.T) {
	// 1. does this setup reproduce wowsims' own saved average (11428.05)?
	bl, fuh := rot("frost_bl_pesti"), rot("frost_uh_pesti")
	play(t, "sanity_frost_saved_is_11428.05", raid("p3_frost", FrostTalents, FrostDefaultGlyphs, bl), encounter(300, 5, 1), 2000, false)

	// 2. where should the 3 Reaping points come from?
	blood := rot("uh_2h_ss", `"spellId":48265`, `"spellId":50689`)
	play(t, "talents_none_wowsims_2H", raid("p4_uh_2h", "-320050500002-"+uh2H, glyphs2H, blood), encounter(300, 5, 1), 2000, false)
	best, bestDps, bestName := "", 0.0, ""
	for name, minus := range map[string]map[int]int{
		"impurity-3": {14: 3}, "necrosis-3": {8: 3}, "bloodcaked-3": {11: 3}, "wandering-3": {26: 3},
		"dirge-2_boneshield-1": {15: 2, 25: 1}, "impurity-2_boneshield-1": {14: 2, 25: 1}, "necrosis-2_boneshield-1": {8: 2, 25: 1},
	} {
		tal := withReaping(minus)
		if d := play(t, "talents_"+name+"_"+tal, raid("p4_uh_2h", tal, glyphs2H, blood), encounter(300, 5, 1), 2000, false); d > bestDps {
			best, bestDps, bestName = tal, d, name
		}
	}
	fmt.Println("RESULT best", bestName, best)
	os.WriteFile("/out/unholy_talents.txt", []byte(bestName+" "+best+"\n"), 0644)

	// 3. reference results
	fights := []struct {
		name    string
		len     float64
		vary    float64
		targets int
	}{{"1t300", 300, 5, 1}, {"1t60", 60, 5, 1}, {"2t300", 300, 5, 2}}
	stats(t, "frost", raid("p3_frost", FrostTalents, FrostDefaultGlyphs, bl))
	stats(t, "unholy", raid("p4_uh_2h", best, glyphs2H, blood))
	for _, f := range fights {
		for name, r := range map[string]*proto.APLRotation{"frost_bl_pesti": bl, "frost_uh_pesti": fuh} {
			play(t, "frost__"+name+"__"+f.name, raid("p3_frost", FrostTalents, FrostDefaultGlyphs, r), encounter(f.len, f.vary, f.targets), 3000, true)
		}
		for name, r := range map[string]*proto.APLRotation{"uh_2h_ss": rot("uh_2h_ss"), "uh_2h_ss_blood": blood, "unholy_dw_ss": rot("unholy_dw_ss")} {
			play(t, "unholy__"+name+"__"+f.name, raid("p4_uh_2h", best, glyphs2H, r), encounter(f.len, f.vary, f.targets), 3000, true)
		}
	}
}
