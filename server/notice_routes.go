package main

import (
	"project-player/server/handlers"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// registerNoticeRoutes branche les notifications : les réglages de chacun, la
// cloche, et les groupes de l'administration.
func registerNoticeRoutes(router *httprouter.Router) {
	router.PUT("/api/me/push/live", handlers.RequireAuth(handlers.SaveLiveActivity))
	router.GET("/api/me/notifications", handlers.RequireAuth(handlers.GetNoticeBell))
	router.POST("/api/me/notifications/read", handlers.RequireAuth(handlers.MarkNoticesRead))
	router.POST("/api/me/notifications/sample", handlers.RequireAuth(handlers.SendNoticeSample))
	router.GET("/api/me/notifications/settings", handlers.RequireAuth(handlers.GetNoticeSettings))
	router.PUT("/api/me/notifications/settings", handlers.RequireAuth(handlers.SaveNoticeSettings))
	router.PUT("/api/me/notifications/devices/:id", handlers.RequireAuth(handlers.SetNoticeDevice))

	router.GET("/api/notification-groups", handlers.RequirePermission(models.PermManageUsers, handlers.ListNoticeGroups))
	router.POST("/api/notification-groups", handlers.RequirePermission(models.PermManageUsers, handlers.SaveNoticeGroup))
	router.PUT("/api/notification-groups/:id", handlers.RequirePermission(models.PermManageUsers, handlers.SaveNoticeGroup))
	router.DELETE("/api/notification-groups/:id", handlers.RequirePermission(models.PermManageUsers, handlers.DeleteNoticeGroup))
}
