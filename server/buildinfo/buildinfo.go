// Package buildinfo dit quelle version du serveur tourne.
package buildinfo

// Version est posée à la compilation de l'image
// (`-ldflags "-X project-player/server/buildinfo.Version=…"`, voir le
// Dockerfile). Un binaire construit à la main reste « dev ».
var Version = "dev"

// Channel est le canal de l'image, posé de la même façon par server.yml :
// « release » depuis `master`, « beta » depuis `beta`, « other » depuis une
// branche personnelle. Vide pour une image de release.yml, que sa version
// `X.Y.Z` suffit à situer, et pour un binaire construit à la main.
//
// La version ne peut pas le dire : server.yml donne `main-<sha>` à toutes ses
// images, celle de production comprise.
var Channel = ""

// TestImage dit si ce serveur est une image de test. Une valeur inconnue répond
// non : se tromper dans l'autre sens enverrait des préversions à tous les
// utilisateurs d'un serveur de production.
func TestImage() bool { return Channel == "beta" || Channel == "other" }
