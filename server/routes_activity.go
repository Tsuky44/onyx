package main

import (
	"project-player/server/handlers"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// registerActivityRoutes : qui regarde quoi, ce qui a été regardé, et depuis
// quels appareils. Tout y parle des comptes des autres : gérer les comptes est
// le droit qu'il faut.
func registerActivityRoutes(router *httprouter.Router) {
	router.GET("/api/admin/activity", handlers.RequirePermission(models.PermManageUsers, handlers.ListNowPlaying))
	// Attendu par le tableau de bord ouvert (long-poll) : le même droit que la
	// liste, dont c'est la version en direct.
	router.GET("/api/admin/activity/live", handlers.RequirePermission(models.PermManageUsers, handlers.GetActivityLive))
	router.GET("/api/admin/history", handlers.RequirePermission(models.PermManageUsers, handlers.ListPlaybackHistory))
	router.DELETE("/api/admin/history", handlers.RequirePermission(models.PermManageUsers, handlers.ClearPlaybackHistory))
	router.GET("/api/admin/history/:id/logs", handlers.RequirePermission(models.PermManageUsers, handlers.GetPlaybackLogs))
	// Les filtres et les chiffres d'un titre ne disent que ce que la liste
	// montre déjà : le même droit qu'elle.
	router.GET("/api/admin/history/:id/title", handlers.RequirePermission(models.PermManageUsers, handlers.GetHistoryTitleStats))
	router.GET("/api/admin/history-filters", handlers.RequirePermission(models.PermManageUsers, handlers.GetHistoryFilters))
	router.GET("/api/admin/playback-logs.zip", handlers.RequirePermission(models.PermManageUsers, handlers.ExportPlaybackLogs))
	// Qui s'est connecté, et quand : ce que /api/admin/devices dit déjà de la
	// dernière fois, pour toutes les fois.
	router.GET("/api/admin/visits", handlers.RequirePermission(models.PermManageUsers, handlers.ListAppVisits))
	router.GET("/api/admin/stats", handlers.RequirePermission(models.PermManageUsers, handlers.GetPlaybackStats))
	router.GET("/api/admin/devices", handlers.RequirePermission(models.PermManageUsers, handlers.ListAllDevices))
	router.DELETE("/api/admin/devices/:id", handlers.RequirePermission(models.PermManageUsers, handlers.RevokeAnyDevice))
}
