import '../../models/server_account.dart';

/// Ce que l'on choisit dans le menu du compte.
sealed class AccountMenuChoice {
  const AccountMenuChoice();
}

/// Une personne de la rangée de profils.
final class AccountMenuProfile extends AccountMenuChoice {
  const AccountMenuProfile(this.account);
  final ServerAccount account;
}

/// Un autre serveur de la partie « serveurs », dépliée.
final class AccountMenuServer extends AccountMenuChoice {
  const AccountMenuServer(this.account);
  final ServerAccount account;
}

/// Les lignes du menu qui ne portent pas de compte.
enum AccountMenuAction implements AccountMenuChoice {
  addProfile,
  addServer,
  retro,
  manageProfiles,
  manageServers,
  watchParty,
  controlTv,
  children,
  settings,
  linkDevice,
  signOut,
}
