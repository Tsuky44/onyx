package streaming

import (
	"bytes"
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// L'image d'arrivée est celle de la seconde demandée, pas l'image clé d'avant :
// agrandie sur la vidéo, une image clé montrait un autre plan.
func TestArrivalArgsDecodeToTheExactSecond(t *testing.T) {
	args := strings.Join(arrivalArgs("/m/film.mkv", 118,
		arrivalShape{width: 1920, matrix: "bt709"}, ToneMapper{}), " ")
	for _, part := range []string{"-ss 118 -i /m/film.mkv", "-map 0:V:0", "-frames:v 1", "-c:v mjpeg"} {
		if !strings.Contains(args, part) {
			t.Errorf("args %q missing %q", args, part)
		}
	}
	for _, banned := range []string{"-noaccurate_seek", "skip_frame"} {
		if strings.Contains(args, banned) {
			t.Errorf("args %q must not carry %q: the picture would be a keyframe, seconds off", args, banned)
		}
	}
}

// Un JPEG est relu en BT.601 : sans cette conversion, l'image changerait de
// teinte au moment de céder la place à la vidéo.
func TestArrivalArgsBringThePictureToJPEGColours(t *testing.T) {
	sdr := strings.Join(arrivalArgs("/m/film.mkv", 10,
		arrivalShape{width: 1280, matrix: "bt709"}, ToneMapper{}), " ")
	want := "scale=1280:-2:flags=bicubic:in_color_matrix=bt709:out_color_matrix=bt601:out_range=pc,format=yuvj420p"
	if !strings.Contains(sdr, want) {
		t.Errorf("args %q missing %q", sdr, want)
	}

	setFilterSetForTest("zscale", "tonemap")
	hdr := strings.Join(arrivalArgs("/m/film.mkv", 10,
		arrivalShape{width: 1920, matrix: "bt2020"}, ToneMapper{Filter: hdrToSDRFilter()}), " ")
	size := strings.Index(hdr, "scale=1920:-2")
	tonemap := strings.Index(hdr, "tonemap=")
	toJPEG := strings.Index(hdr, "scale=in_color_matrix=bt709:out_color_matrix=bt601:out_range=pc")
	if size < 0 || tonemap < size || toJPEG < tonemap {
		t.Errorf("scale, then tone mapping, then the JPEG matrix: %q", hdr)
	}
}

func TestArrivalShapeNeverUpscalesAndGuessesTheMatrix(t *testing.T) {
	cases := []struct {
		name  string
		video *VideoStreamInfo
		want  arrivalShape
	}{
		{"4K", &VideoStreamInfo{Width: 3840, Height: 2160, ColorSpace: "bt2020nc"}, arrivalShape{1920, "bt2020"}},
		{"1080p tagged", &VideoStreamInfo{Width: 1920, Height: 1080, ColorSpace: "bt709"}, arrivalShape{1920, "bt709"}},
		{"720p untagged", &VideoStreamInfo{Width: 1280, Height: 720}, arrivalShape{1280, "bt709"}},
		{"DVD untagged", &VideoStreamInfo{Width: 720, Height: 576}, arrivalShape{720, "bt601"}},
		{"odd width", &VideoStreamInfo{Width: 853, Height: 480, ColorSpace: "smpte170m"}, arrivalShape{852, "bt601"}},
		{"unknown", nil, arrivalShape{arrivalUnknownWidth, "bt709"}},
	}
	for _, c := range cases {
		if got := arrivalShapeFor(c.video); got != c.want {
			t.Errorf("%s: shape = %+v, want %+v", c.name, got, c.want)
		}
	}
}

// Rien sur le disque, et la place prise au survol est rendue.
func TestArrivalRunsInTheForegroundAndKeepsNothing(t *testing.T) {
	g := newPreviewGenerator(t.TempDir(), nil)
	g.run = func(ctx context.Context, args []string, background bool) ([]byte, error) {
		if background {
			t.Error("the arrival picture is awaited: it must not run at background priority")
		}
		if !strings.Contains(strings.Join(args, " "), "-ss 42 -i /m/film.mkv") {
			t.Errorf("args = %v", args)
		}
		return []byte("jpeg"), nil
	}
	set := testPreviewSet(t, g, 10)
	set.arrival = arrivalShape{width: 1920, matrix: "bt709"}
	data, err := g.arrival(context.Background(), set, 42)
	if err != nil || string(data) != "jpeg" {
		t.Fatalf("arrival = %q, %v", data, err)
	}
	if len(g.foreground) != 0 {
		t.Fatal("the foreground slot was not given back")
	}
	if entries, _ := os.ReadDir(g.root); len(entries) != 0 {
		t.Fatalf("the arrival picture left %d entries on disk", len(entries))
	}

	g.run = func(ctx context.Context, args []string, background bool) ([]byte, error) {
		return nil, nil
	}
	if _, err := g.arrival(context.Background(), set, 42); err == nil {
		t.Fatal("an empty extraction must be an error")
	}
}

// Le vrai FFmpeg sur un extrait généré : l'image sort en JPEG, à la largeur
// du fichier quand elle est sous le plafond.
func TestArrivalExtractionWithFFmpeg(t *testing.T) {
	if _, err := exec.LookPath("ffmpeg"); err != nil {
		t.Skip("ffmpeg not installed")
	}
	dir := t.TempDir()
	media := filepath.Join(dir, "clip.mkv")
	gen := exec.Command("ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
		"-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=24", "-t", "30",
		"-c:v", "libx264", "-preset", "ultrafast", "-g", "48", media)
	if out, err := gen.CombinedOutput(); err != nil {
		t.Skipf("cannot generate test clip: %v %s", err, out)
	}
	info, err := os.Stat(media)
	if err != nil {
		t.Fatal(err)
	}
	probe := &ProbeResult{Duration: 30, Video: &VideoStreamInfo{Width: 1280, Height: 720}}
	g := newPreviewGenerator(filepath.Join(dir, "previews"), nil)
	set := newPreviewSet(g.root, 1, media, info, probe, 30)
	if set.arrival != (arrivalShape{width: 1280, matrix: "bt709"}) {
		t.Fatalf("arrival shape = %+v", set.arrival)
	}
	data, err := g.arrival(context.Background(), set, 17)
	if err != nil {
		t.Fatal(err)
	}
	if len(data) < 1000 || !bytes.HasPrefix(data, []byte{0xFF, 0xD8}) {
		t.Fatalf("the arrival picture is not a JPEG (%d bytes)", len(data))
	}
}
