package releasedl

import (
	"cmp"
	"errors"
	"regexp"
	"slices"
	"strconv"
)

// prereleasesPage est le nombre de Releases lues d'un coup. Chacune porte déjà
// un installeur par plateforme (release.yml reprend ceux qu'il n'a pas
// reconstruits) : une seule page suffit à toutes les trouver.
const prereleasesPage = "30"

var (
	versionTag    = regexp.MustCompile(`^v(\d+)\.(\d+)\.(\d+)$`)
	installerName = regexp.MustCompile(`^Onyx-(\d+)\.(\d+)\.(\d+)(-.+)$`)
)

type version [3]int

func (v version) compare(o version) int { return slices.Compare(v[:], o[:]) }

func parseVersion(parts []string) (version, bool) {
	var v version
	for i := range v {
		n, err := strconv.Atoi(parts[i])
		if err != nil {
			return version{}, false // un nombre démesuré n'est pas une version
		}
		v[i] = n
	}
	return v, true
}

// newestInstallers réunit l'installeur le plus récent de chaque plateforme,
// préversions comprises, comme s'ils venaient d'une même Release.
//
// Prendre la dernière Release telle quelle ne suffit pas : une plateforme non
// reconstruite y garde l'installeur de la dernière version stable. La v1.3.7
// portait ainsi un Windows en 1.3.0, alors que la v1.3.6 en avait un à elle, et
// une app déjà en 1.3.2 n'y voyait aucune mise à jour.
func newestInstallers(releases []release) (*release, error) {
	type pick struct {
		asset   Asset
		version version
		from    version
	}
	best := map[string]pick{}
	for _, rel := range releases {
		tag := versionTag.FindStringSubmatch(rel.Tag)
		if tag == nil {
			continue
		}
		from, ok := parseVersion(tag[1:])
		if !ok {
			continue
		}
		for _, a := range rel.Assets {
			name := installerName.FindStringSubmatch(a.Name)
			if name == nil {
				continue
			}
			v, ok := parseVersion(name[1:4])
			if !ok {
				continue
			}
			// À version égale, la Release la plus ancienne : le même fichier,
			// repris par chaque Release suivante, changerait sinon de dossier
			// de cache et serait retéléchargé à chaque publication.
			kept, exists := best[name[4]]
			if exists && cmp.Or(v.compare(kept.version), kept.from.compare(from)) <= 0 {
				continue
			}
			a.Tag = rel.Tag
			best[name[4]] = pick{asset: a, version: v, from: from}
		}
	}
	if len(best) == 0 {
		return nil, errors.New("aucune Release ne porte d'installeur")
	}
	merged := &release{}
	var newest version
	for _, p := range best {
		merged.Assets = append(merged.Assets, p.asset)
		if merged.Tag == "" || p.from.compare(newest) > 0 {
			merged.Tag, newest = p.asset.Tag, p.from
		}
	}
	slices.SortFunc(merged.Assets, func(a, b Asset) int { return cmp.Compare(a.Name, b.Name) })
	return merged, nil
}
