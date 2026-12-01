/// L'adresse d'une image donnée par un compagnon de demandes : un chemin TMDB
/// (`/abc.jpg`), servi à la taille [size] (`w185`, `w342`…), ou une adresse
/// complète, rendue telle quelle. La préfixer une seconde fois donnait
/// `…/w185https://…`, une adresse morte et une carte vide.
String? tmdbImageUrl(String? path, String size) {
  final value = path?.trim() ?? '';
  if (value.isEmpty) return null;
  if (value.startsWith('http://') || value.startsWith('https://')) {
    return value;
  }
  return 'https://image.tmdb.org/t/p/$size$value';
}
