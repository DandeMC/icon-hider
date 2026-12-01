//
//  MenuBarPrivate.h
//  Icon Hider
//
//  Brücke zum privaten Framework MenuBarClientCore von macOS 27. Dessen
//  „Assessment Mode“ (Prüfungsmodus) kann die Menüleiste auf eine Liste
//  erlaubter Apps beschränken; macOS versteckt dann alle anderen Icons selbst.
//  Entdeckt und dokumentiert hat diesen Weg das Projekt Hidden Bar
//  (github.com/consolelabs/hidden, MIT-Lizenz).
//
//  Alles wird zur Laufzeit aufgelöst: Fehlt das Framework oder hat Apple es
//  geändert, meldet die Brücke „nicht verfügbar“, statt die App abstürzen zu lassen.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Ob Framework, beide Klassen und alle benutzten Selektoren vorhanden sind.
BOOL MBPAssessmentIsAvailable(void);

/// Warum der Prüfungsmodus nicht verfügbar ist (für die Diagnose), sonst nil.
NSString * _Nullable MBPAssessmentUnavailableReason(void);

/// Hält nur die angegebenen Systemelemente und Apps sichtbar; macOS versteckt
/// alle anderen Menüleisten-Icons. Die Completion läuft immer auf der Main-Queue,
/// entweder mit dem Assertion-Objekt (die Einschränkung gilt, bis es
/// invalidiert wird oder dieser Prozess endet) oder mit einem Fehler.
void MBPAssessmentActivate(NSArray<NSNumber *> *allowedSystemItems,
                           NSArray<NSString *> *allowedBundleIdentifiers,
                           void (^completion)(id _Nullable assertion, NSError * _Nullable error));

/// Hebt eine aktive Einschränkung auf.
void MBPAssessmentInvalidate(id assertion);

NS_ASSUME_NONNULL_END
