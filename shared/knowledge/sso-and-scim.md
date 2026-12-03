# SSO and SCIM

- SAML SSO is available on Business and Enterprise. Supported identity providers: Okta, Microsoft Entra ID, Google Workspace, and any SAML 2.0 provider.
- Setup: an owner or admin opens Settings > Security > SSO, verifies the company domain with a DNS TXT record, then enters the provider's metadata URL.
- Once SSO is enforced, members with an email on the verified domain must sign in through SSO. Guests still use a password or Google/Microsoft login.
- SCIM provisioning (automatic member creation and removal) is Enterprise only, with Okta and Entra ID.
