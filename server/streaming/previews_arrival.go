package streaming

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"strings"

	"project-player/server/playbackauth"
)

// L'image d'arrivée d'un saut : celle de la seconde exacte où « Passer
// l'intro » dépose la lecture, en grand. Le lecteur la demande pendant le
// compte à rebours, la montre dans sa pastille, puis l'ouvre sur tout l'écran
// le temps que la lecture s'y pose. Voir
// docs/adr/2026-12-01-fytroz-l-image-d-arrivee-sort-de-la-pastille.md.
//
// Ce n'est pas une image de la barre de lecture. Celles-là sont des images
// clés, à plusieurs secondes de la cible, en 480 pixels, aux couleurs à peu
// près justes : agrandies sur la vidéo, elles montraient un autre plan, flou.
// Celle-ci est décodée jusqu'à la seconde demandée (pas de -noaccurate_seek,
// pas de -skip_frame), à la largeur d'un écran, et ramenée à la matrice du
// JPEG pour que ses couleurs soient celles du film.
//
// Rien n'est gardé sur le disque : une image par saut, demandée une fois.
const (
	// arrivalPrefix distingue « at-<seconde>.jpg » d'une image de la barre,
	// « <rang>.jpg », sur la même route et avec le même ticket.
	arrivalPrefix = "at-"
	// arrivalWidth est la largeur de l'image, jamais plus que celle du fichier.
	// Un écran 4K l'agrandit le temps d'un fondu ; au-delà, le décodage du JPEG
	// pèserait sur un téléviseur pour une image qu'on voit une seconde.
	arrivalWidth = 1920
	// Sans largeur connue, celle d'un fichier 720p : agrandir un fichier plus
	// petit ne lui ajoute rien.
	arrivalUnknownWidth = 1280
	// Décoder d'une image clé à la cible, c'est jusqu'à un GOP entier, et le
	// compte à rebours ne dure que cinq secondes : quatre fils, le temps d'une
	// image, là où une vignette de la barre en prend deux.
	arrivalThreads = 4
	// La matrice d'un JPEG (JFIF), celle que tout décodeur lui suppose.
	jpegMatrix = "bt601"
)

// arrivalShape dit comment tirer l'image d'arrivée d'un fichier.
type arrivalShape struct {
	width int
	// matrix est la matrice YCbCr du fichier, dans les mots du filtre scale.
	matrix string
}

// arrivalShapeFor lit la largeur et la matrice dans la sonde. Un fichier qui
// ne dit pas sa matrice suit la règle des lecteurs : BT.709 en haute
// définition, BT.601 en dessous.
func arrivalShapeFor(v *VideoStreamInfo) arrivalShape {
	if v == nil || v.Width <= 0 {
		return arrivalShape{width: arrivalUnknownWidth, matrix: "bt709"}
	}
	width := v.Width
	if width > arrivalWidth {
		width = arrivalWidth
	}
	width -= width % 2
	if width < 2 {
		width = 2
	}
	return arrivalShape{width: width, matrix: scaleMatrixFor(v)}
}

func scaleMatrixFor(v *VideoStreamInfo) string {
	switch strings.ToLower(v.ColorSpace) {
	case "bt709":
		return "bt709"
	case "smpte170m", "bt470bg":
		return "bt601"
	case "smpte240m":
		return "smpte240m"
	case "fcc":
		return "fcc"
	case "bt2020nc", "bt2020c":
		return "bt2020"
	}
	if v.Width >= 1280 || v.Height > 576 {
		return "bt709"
	}
	return "bt601"
}

// arrivalArgs tire l'image de la seconde [second], en JPEG sur la sortie.
//
// La mise à l'échelle passe avant le tone mapping, comme pour les images de la
// barre. La dernière étape ramène l'image à la matrice et à la plage d'un
// JPEG : sans elle un fichier BT.709 serait relu en BT.601, les rouges et les
// verts un peu décalés, et l'image changerait de teinte en cédant la place à
// la vidéo.
func arrivalArgs(filePath string, second int, shape arrivalShape, tonemap ToneMapper) []string {
	args := []string{"-hide_banner", "-loglevel", "error", "-nostdin",
		"-threads", strconv.Itoa(arrivalThreads)}
	if tonemap.Vulkan {
		args = append(args, vulkanInitArgs()...)
	}
	args = append(args,
		"-ss", strconv.Itoa(second),
		"-i", filePath,
		"-map", "0:V:0", "-an", "-sn", "-dn",
		"-frames:v", "1",
	)
	size := fmt.Sprintf("scale=%d:-2:flags=bicubic", shape.width)
	toJPEG := func(from string) string {
		return "in_color_matrix=" + from + ":out_color_matrix=" + jpegMatrix + ":out_range=pc"
	}
	var filters []string
	if tonemap.Filter != "" {
		// Les deux tone mappers rendent du BT.709.
		filters = []string{size, tonemap.Filter, "scale=" + toJPEG("bt709")}
	} else {
		filters = []string{size + ":" + toJPEG(shape.matrix)}
	}
	filters = append(filters, "format=yuvj420p")
	return append(args,
		"-vf", strings.Join(filters, ","),
		"-c:v", "mjpeg", "-q:v", "2",
		"-f", "image2pipe", "pipe:1",
	)
}

// arrival tire l'image d'arrivée de [second]. Elle prend une des places des
// demandes au survol, et rend la sienne si la demande s'en va avant.
func (g *previewGenerator) arrival(ctx context.Context, set *previewSet, second int) ([]byte, error) {
	select {
	case g.foreground <- struct{}{}:
		defer func() { <-g.foreground }()
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	data, err := g.run(ctx, arrivalArgs(set.filePath, second, set.arrival, set.tonemap), false)
	if err != nil {
		return nil, err
	}
	if len(data) == 0 {
		return nil, errors.New("ffmpeg produced no picture")
	}
	return data, nil
}

// serveArrival répond à GET /api/v1/media/:id/previews/at-<seconde>.jpg.
func (h *Handler) serveArrival(w http.ResponseWriter, r *http.Request, mediaID int, at string) {
	second, err := strconv.Atoi(at)
	if err != nil || second < 0 {
		http.Error(w, "invalid arrival second", http.StatusBadRequest)
		return
	}
	w, allowed := playbackauth.Protect(w, r, h.tickets, mediaID)
	if !allowed {
		return
	}
	set, err := h.previewSetFor(mediaID)
	if err != nil {
		http.Error(w, "previews unavailable", http.StatusNotFound)
		return
	}
	// Le manifeste couvre toute la durée : au-delà, il n'y a pas d'image.
	if second >= set.manifest.Count*set.manifest.Interval {
		http.Error(w, "arrival second out of range", http.StatusNotFound)
		return
	}
	data, err := h.previews.arrival(r.Context(), set, second)
	if err != nil {
		if r.Context().Err() == nil {
			log.Printf("previews: media %d arrival at %ds: %v", mediaID, second, err)
			http.Error(w, "arrival extraction failed", http.StatusInternalServerError)
		}
		return
	}
	w.Header().Set("Content-Type", "image/jpeg")
	w.Header().Set("Content-Length", strconv.Itoa(len(data)))
	_, _ = w.Write(data)
}
