// Package hoststats lit l'état de la machine qui porte le serveur : la place
// sur ses disques et l'occupation de ses processeurs. Le tableau de bord
// d'administration l'affiche, et le transcodage refuse de démarrer quand le
// disque de travail est presque plein.
//
// Pas de dépendance (gopsutil pèserait plus lourd que tout le reste) : les
// appels système suffisent, un fichier par plateforme.
package hoststats

import "sort"

// Disk est la place d'un système de fichiers. Free est ce qu'un utilisateur
// ordinaire peut encore écrire : la réserve de root n'en fait pas partie,
// elle ne servira jamais au serveur.
type Disk struct {
	TotalBytes uint64
	FreeBytes  uint64
}

// UsedFraction est la part occupée, entre 0 et 1. La réserve de root compte
// comme occupée : c'est ce qui manque pour écrire.
func (d Disk) UsedFraction() float64 {
	if d.TotalBytes == 0 {
		return 0
	}
	if d.FreeBytes >= d.TotalBytes {
		return 0
	}
	return float64(d.TotalBytes-d.FreeBytes) / float64(d.TotalBytes)
}

// DiskOf rend la place du système de fichiers qui porte path.
func DiskOf(path string) (Disk, error) { return diskOf(path) }

// FreeBytes rend seulement la place libre sous path.
func FreeBytes(path string) (uint64, error) {
	d, err := diskOf(path)
	return d.FreeBytes, err
}

// Volume est un disque et les dossiers qu'on lui a demandés qui s'y trouvent.
type Volume struct {
	Disk
	// Paths : les clés données à Volumes, dans l'ordre où elles sont venues.
	Paths []string
}

// Volumes regroupe des dossiers par disque : deux bibliothèques sur le même
// disque ne font qu'une barre, sinon la place libre se lirait deux fois. Un
// dossier illisible (disque débranché, montage absent) est laissé de côté :
// le tableau de bord montre ce qu'il sait mesurer.
func Volumes(paths []string) []Volume {
	byID := map[string]int{}
	var out []Volume
	for _, path := range paths {
		id, err := volumeID(path)
		if err != nil {
			continue
		}
		if i, ok := byID[id]; ok {
			out[i].Paths = append(out[i].Paths, path)
			continue
		}
		d, err := diskOf(path)
		if err != nil || d.TotalBytes == 0 {
			continue
		}
		byID[id] = len(out)
		out = append(out, Volume{Disk: d, Paths: []string{path}})
	}
	// Le plus plein d'abord : c'est celui qu'on vient regarder.
	sort.SliceStable(out, func(i, j int) bool {
		return out[i].UsedFraction() > out[j].UsedFraction()
	})
	return out
}
