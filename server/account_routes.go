package main

import (
	"project-player/server/handlers"
	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

// registerAccountRoutes branche l'administration des comptes : leurs droits, ce
// que reçoit un compte qui arrive, les invitations et les demandes d'accès.
func registerAccountRoutes(router *httprouter.Router) {
	// User administration & invitations (lot A).
	router.GET("/api/users", handlers.RequirePermission(models.PermManageUsers, handlers.ListUsers))
	router.PUT("/api/users/:id/permissions", handlers.RequirePermission(models.PermManageUsers, handlers.UpdateUserPermissions))
	// Les droits de plusieurs comptes, et ceux d'un compte qui arrive : la même
	// garde que les droits d'un seul, et les mêmes bornes dans les handlers.
	router.PUT("/api/account-rights", handlers.RequirePermission(models.PermManageUsers, handlers.UpdateAccountRights))
	router.GET("/api/account-defaults", handlers.RequirePermission(models.PermManageUsers, handlers.GetAccountDefaults))
	router.PUT("/api/account-defaults", handlers.RequirePermission(models.PermManageUsers, handlers.SaveAccountDefaults))
	router.POST("/api/users/:id/password", handlers.RequirePermission(models.PermManageUsers, handlers.ResetUserPassword))
	router.GET("/api/users/:id/password-reset", handlers.RequirePermission(models.PermManageUsers, handlers.GetPasswordResetPhones))
	router.POST("/api/users/:id/password-reset", handlers.RequirePermission(models.PermManageUsers, handlers.CreatePasswordReset))
	router.DELETE("/api/users/:id/otp", handlers.RequirePermission(models.PermManageUsers, handlers.ResetUserOTP))
	router.DELETE("/api/users/:id", handlers.RequirePermission(models.PermManageUsers, handlers.DeleteUser))
	// Faire d'un compte un profil enfant, ou lui rendre ses droits (ADR
	// 2026-12-18-fytroz-profil-enfant) : c'est changer ce qu'il peut faire,
	// donc manage_users comme ses permissions. L'enfant n'a aucun droit et ne
	// peut pas s'en défaire.
	router.PUT("/api/users/:id/child-mode", handlers.RequirePermission(models.PermManageUsers, handlers.SetChildMode))
	// Qui sont ses parents décide de qui peut lui ouvrir un titre : même garde.
	router.PUT("/api/users/:id/guardians", handlers.RequirePermission(models.PermManageUsers, handlers.SetChildGuardians))
	router.PUT("/api/users/:id/tonight", handlers.RequirePermission(models.PermManageUsers, handlers.SetUserTonight))
	// Ownership transfer is owner-only; the handler checks that itself.
	router.POST("/api/users/:id/transfer-ownership", handlers.RequirePermission(models.PermManageUsers, handlers.TransferOwnership))

	// Invitations: invite_users is enough. Holding manage_users widens the list
	// from "my links" to "every link", inside the handlers.
	invitePerms := []models.Permission{models.PermInviteUsers, models.PermManageUsers}
	router.GET("/api/invitations", handlers.RequireAnyPermission(invitePerms, handlers.ListInvitations))
	router.POST("/api/invitations", handlers.RequireAnyPermission(invitePerms, handlers.CreateInvitation))
	router.DELETE("/api/invitations/:token", handlers.RequireAnyPermission(invitePerms, handlers.RevokeInvitation))

	// Accepter une demande, c'est ce que fait déjà un lien d'invitation, donc
	// invite_users suffit — et le gabarit borne ce que cela accorde, exactement
	// comme pour un lien.
	router.GET("/api/access-requests", handlers.RequireAnyPermission(invitePerms, handlers.ListAccessRequests))
	router.POST("/api/access-requests/:id/approve", handlers.RequireAnyPermission(invitePerms, handlers.ApproveAccessRequest))
	router.POST("/api/access-requests/:id/deny", handlers.RequireAnyPermission(invitePerms, handlers.DenyAccessRequest))
}
