package capacity

import "testing"

// La carte NVIDIA telle que le planificateur la voit en prod : h264_nvenc a la
// surface `cuda`, l'essai filters/cuda a passé, et le banc ne mesure ni NVDEC
// ni scale_cuda (sur 24 images, le démarrage de CUDA y pèse plus que le
// travail : mesuré sur la P2200 le 2026-12-09).

var cudaFilters = TrialResult{Name: TrialFiltersPrefix + "cuda", Works: true, Choice: "cuda", GPU: true}

// p2200 est l'Unraid de fytroz : i7-10700K à seize threads et Quadro P2200,
// avec les coûts de son capacity-profile.json du 2026-12-08.
func p2200(encoders ...EncoderCandidate) *Profile {
	t := cpuCosts(0.002446, 0.004625, 0.001341, 0.055028, 0.02264, 0.020224, 0.009633)
	t["tonemap:"+ToneMapLibplacebo] = Cost{CPU: 0.00508, Compute: 0.004651}
	t["encode:h264_nvenc"] = Cost{CPU: 0.003129, Encode: 0.003465}
	if len(encoders) == 0 {
		encoders = []EncoderCandidate{x264, nvenc}
	}
	return machine(16, t, encoders, cudaFilters, vulkanGPU)
}

// La chaîne CUDA reste une recette sans mise à l'échelle mesurée : elle prend
// la référence du circuit, marquée estimée.
func TestPlanPipeline_CUDAChainNeedsNoMeasuredScale(t *testing.T) {
	for _, r := range enumerate(uhdHDR10ToFHD, p2200(), false) {
		if r.Encoder != "h264_nvenc" {
			continue
		}
		if r.Decode != "cuda" || r.Scale != "cuda" || !r.Estimated {
			t.Errorf("recette NVENC %s, voulu la chaîne cuda estimée", r.Pipeline)
		}
		return
	}
	t.Fatal("h264_nvenc absent des recettes : la chaîne CUDA n'a pas de coût de mise à l'échelle")
}

// VIDEO_ENCODER=auto sur la P2200 : NVENC est le seul candidat, libx264 le
// repli. Avant la correction, la recette NVENC disparaissait et toutes les
// sessions partaient sur le repli.
func TestPlanPipeline_ForcedNVENCIsNotLeftForItsFallback(t *testing.T) {
	fallback := x264
	fallback.Fallback = true
	p := p2200(nvenc, fallback)
	for name, job := range map[string]Job{
		"4K HDR10": uhdHDR10ToFHD, "1080p HEVC": fhdHEVCToH264, "1080p→720p": fhdH264To720,
	} {
		got, ok := PlanPipeline(job, p, Load{})
		if !ok || got.Encoder != "h264_nvenc" || got.Decode != "cuda" || got.Scale != "cuda" {
			t.Errorf("%s : %s, voulu h264_nvenc sur la chaîne cuda", name, got)
		}
	}
}

// Sans VIDEO_ENCODER, la règle de l'ADR du planificateur tient sur la P2200 :
// x264 tant qu'il tient avec de la marge, NVENC quand il ne suit plus.
func TestPlanPipeline_P2200KeepsX264UntilItCannotKeepUp(t *testing.T) {
	slow := uhdHDR10ToFHD
	slow.Slowdown = 4 // le Dune du 2026-12-09 : 0,40× vu pour 4,24× prévu
	cases := []struct {
		name                    string
		job                     Job
		encoder, preset, decode string
	}{
		{"4K HDR10 au repos", uhdHDR10ToFHD, "libx264", "veryfast", "cpu"},
		{"1080p→720p au repos", fhdH264To720, "libx264", "veryfast", "cpu"},
		{"4K HDR10 qui rame", slow, "h264_nvenc", "", "cuda"},
	}
	for _, c := range cases {
		got, ok := PlanPipeline(c.job, p2200(), Load{})
		if !ok || got.Encoder != c.encoder || got.Preset != c.preset || got.Decode != c.decode {
			t.Errorf("%s : %s, voulu %s %s décodage=%s", c.name, got, c.encoder, c.preset, c.decode)
		}
	}
}

// Une machine qui a les deux circuits : la chaîne CUDA ne compte pas le
// décodage VAAPI mesuré sur l'iGPU.
func TestPlanPipeline_CUDAChainNeverBorrowsTheVAAPIDecode(t *testing.T) {
	costs := intelGPU(cpuCosts(0.002446, 0.004625, 0.001341, 0.055028, 0.02264, 0.020224, 0.009633), 0.005)
	costs["encode:h264_nvenc"] = Cost{CPU: 0.003129, Encode: 0.003465}
	p := machine(16, costs, []EncoderCandidate{x264, vaapiH264, nvenc}, vaapiFilters, cudaFilters, vulkanGPU)
	seen := map[string]bool{}
	for _, r := range enumerate(fhdHEVCToH264, p, false) {
		switch r.Encoder {
		case "h264_nvenc":
			seen[r.Encoder] = true
			if r.Cost.Decode != 0 {
				t.Errorf("NVENC compte le décodeur VAAPI : %+v", r.Cost)
			}
		case "h264_vaapi":
			seen[r.Encoder] = true
			if r.Cost.Decode == 0 {
				t.Errorf("VAAPI perd son décodage mesuré : %+v", r.Cost)
			}
		}
	}
	if !seen["h264_nvenc"] || !seen["h264_vaapi"] {
		t.Fatalf("recettes vues : %v", seen)
	}
}

// Les variantes de décodage gardent les noms que le banc et les caches écrits
// connaissent.
func TestDecodeVariantKeepsTheCachedNames(t *testing.T) {
	for _, c := range []struct {
		heavy      bool
		path, want string
	}{
		{false, "cpu", DecodeH264CPU},
		{true, "cpu", DecodeHEVC10CPU},
		{false, "vaapi", DecodeH264VAAPI},
		{true, "vaapi", DecodeHEVC10VAAPI},
		{true, "cuda", "hevc10/cuda"},
	} {
		if got := decodeVariant(c.heavy, c.path); got != c.want {
			t.Errorf("decodeVariant(%v, %q) = %q, voulu %q", c.heavy, c.path, got, c.want)
		}
	}
}
