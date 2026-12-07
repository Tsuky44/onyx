cmake_minimum_required(VERSION 3.14)
project(onyx_legacy_launcher LANGUAGES CXX)

# app.exe : l'ancien nom de l'exe d'Onyx, devenu un lanceur d'Onyx.exe (voir
# docs/adr/2026-12-07-tsuky-exe-windows-renomme-onyx.md). Le programme de mise
# a jour des versions d'avant le renommage refuse un paquet sans app.exe et le
# relance apres l'echange ; les raccourcis et epinglages deja poses visent aussi
# app.exe. Installe a cote d'Onyx.exe par le CMakeLists.txt parent.

add_executable(onyx-legacy-launcher WIN32
  "main.cpp"
  "launcher.rc"
)
set_target_properties(onyx-legacy-launcher PROPERTIES OUTPUT_NAME "app")

apply_standard_settings(onyx-legacy-launcher)
# Les messages sont en francais dans le source : sans /utf-8, MSVC lit un
# fichier sans BOM en cp1252.
target_compile_options(onyx-legacy-launcher PRIVATE /utf-8)

# Meme version que l'app : le programme de mise a jour d'une version anterieure
# lit celle d'app.exe pour refuser un retour en arriere.
target_compile_definitions(onyx-legacy-launcher PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(onyx-legacy-launcher PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(onyx-legacy-launcher PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(onyx-legacy-launcher PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(onyx-legacy-launcher PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")
target_compile_definitions(onyx-legacy-launcher PRIVATE "NOMINMAX")
