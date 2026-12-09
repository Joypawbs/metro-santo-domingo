# Security Specification — Phase 0: Payload-First Security TDD

## 1. Data Invariants & Privacy by Design (Ley 172-13)
1. **No PII Stored in Firestore**: Conformant with Dominican Republic Law 172-13 on Personal Data Protection, no user emails, phone numbers, or home addresses are stored in Firestore collections. Only the opaque `userId` (`request.auth.uid`) is stored.
2. **Strict Ownership (`SavedRoute` & `StationValidationReport`)**: A document in `/saved_routes/{routeId}` or `/station_validations/{validationId}` can only be created, read, listed, or deleted by the authenticated, email-verified user whose `request.auth.uid` strictly matches `resource.data.userId` (or `request.resource.data.userId` on creation).
3. **Immutable Audit Trail**: Once a `StationValidationReport` or `SavedRoute` is created with `createdAt == request.time`, it is immutable (`allow update: if false;`), preventing update-gap attacks or tampering with audit timestamps.
4. **Strict Boundary & Coordinate Constraints**: All string fields enforce `minLength` and `maxLength` bounds, IDs enforce `^[a-zA-Z0-9_\-]+$`, fares are strictly constrained to `20` or `35` DOP, and coordinates are bounded to Dominican Republic geographic limits (`lat` between 17.0 and 20.5, `lng` between -72.5 and -68.0).

## 2. The "Dirty Dozen" Payloads (Adversarial Attack Vectors)
1. **Unauthenticated Write**: Creating `/saved_routes/route_1` with `auth = null` -> `PERMISSION_DENIED`.
2. **Unverified Email Spoof**: Creating `/saved_routes/route_1` with `auth.uid = 'user_1'` but `email_verified = false` -> `PERMISSION_DENIED`.
3. **Identity Spoofing**: User `'user_1'` creating `/saved_routes/route_1` with `userId: 'user_2'` -> `PERMISSION_DENIED`.
4. **Shadow Field Injection**: Creating `/saved_routes/route_1` with an extra undeclared property `isAdmin: true` -> `PERMISSION_DENIED`.
5. **ID Poisoning**: Creating `/saved_routes/bad$id!@#` with invalid characters in path variable -> `PERMISSION_DENIED`.
6. **Resource Exhaustion (1MB String)**: Creating `/saved_routes/route_1` with `label` length > 80 chars -> `PERMISSION_DENIED`.
7. **Fare Tampering**: Creating `/saved_routes/route_1` with `estimatedFareDOP: -50` (not 20 or 35) -> `PERMISSION_DENIED`.
8. **Timestamp Forgery**: Creating `/saved_routes/route_1` with a past client timestamp `createdAt != request.time` -> `PERMISSION_DENIED`.
9. **Unauthorized List Scraping**: Listing `/saved_routes` without filtering by `resource.data.userId == request.auth.uid` -> `PERMISSION_DENIED`.
10. **Cross-Tenant Read**: User `'user_2'` attempting `get` on `/station_validations/val_1` owned by `'user_1'` -> `PERMISSION_DENIED`.
11. **Out-of-Bounds Coordinates**: Creating `/station_validations/val_1` with `verifiedLat: 85.0, verifiedLng: 120.0` (outside Dominican Republic) -> `PERMISSION_DENIED`.
12. **Update-Gap / Mutation of Immutable Audit Record**: Attempting `update` on `/station_validations/val_1` after creation -> `PERMISSION_DENIED`.
