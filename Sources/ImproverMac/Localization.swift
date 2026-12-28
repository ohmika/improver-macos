import Foundation

enum AppLanguage: String, CaseIterable {
    case english = "en"
    case dutch = "nl"
}

struct Strings {
    let language: AppLanguage
    func t(_ en: String, _ nl: String) -> String { language == .english ? en : nl }
    var photoTitle: String { t("PHOTO RESTORATION & EXPANSION", "FOTORESTAURATIE & UITBREIDING") }
    var photoIntro: String { t("AI models are bundled with the app; processing works fully offline on this Mac.", "AI-modellen zitten in de app; verwerken werkt volledig offline op deze Mac.") }
    var optionalModels: String { t("OPTIONAL RESTORATION MODELS", "OPTIONELE RESTAURATIEMODELLEN") }
    var upscaleModels: String { t("PHOTO UPSCALING MODELS", "FOTO-VERGROOTMODELLEN") }
    var execution: String { t("PHOTO AI EXECUTION", "FOTO-AI-UITVOERING") }
    var installed: String { t("INSTALLED", "GEÏNSTALLEERD") }
    var missing: String { t("MISSING", "ONTBREEKT") }
    var choosePhoto: String { t("Choose photo", "Kies foto") }
    var chooseMultiple: String { t("Choose multiple", "Kies meerdere") }
    var aiSize: String { t("AI size (longest side)", "AI-grootte (langste zijde)") }
    var enhanceFaces: String { t("Enhance faces (GFPGAN)", "Gezichten verbeteren (GFPGAN)") }
    var detailStrength: String { t("AI detail strength", "AI-detailsterkte") }
    var sharpness: String { t("Extra sharpness", "Extra scherpte") }
    var autoModel: String { t("Auto model per photo", "Automatisch model per foto") }
    var restore: String { t("1. Restore photo", "1. Foto herstellen") }
    var expand: String { t("Expand canvas", "Canvas uitbreiden") }
    func expandButton(_ label: String) -> String { t("2. Expand \(label)", "2. Uitbreiden \(label)") }
    var batchRestore: String { t("Restore batch", "Batch herstellen") }
    var batchExpand: String { t("Expand batch", "Batch uitbreiden") }
    var batchBoth: String { t("Restore + expand batch", "Batch herstellen + uitbreiden") }
    var cancel: String { t("Cancel", "Annuleren") }
    var clear: String { t("Clear", "Wissen") }
    var remove: String { t("Remove", "Verwijderen") }
    var original: String { t("Original", "Origineel") }
    var restored: String { t("Restored", "Hersteld") }
    var expanded: String { t("Expanded", "Uitgebreid") }
    var before: String { t("Before", "Voor") }
    var after: String { t("After", "Na") }
    var analysis: String { t("Photo analysis", "Fotoanalyse") }
    var done: String { t("Done", "Klaar") }
    var savedTo: String { t("Saved to Downloads/Improver", "Opgeslagen in Downloads/Improver") }
    var dropHint: String { t("Drop photos here, or choose them with the buttons above.", "Sleep foto's hierheen, of kies ze met de knoppen hierboven.") }
    var videoTitle: String { t("VIDEO ENHANCEMENT", "VIDEOVERBETERING") }
    var videoIntro: String { t("Enhance videos with AI, adjust output quality and process one video or a batch of videos.", "Verbeter video's met AI, pas de uitvoerkwaliteit aan en verwerk één video of een batch.") }
    var videoModel: String { t("VIDEO AI MODEL", "VIDEO-AI-MODEL") }
    var autoVideoModel: String { t("Automatically choose a video model", "Automatisch een videomodel kiezen") }
    var chooseVideoSection: String { t("VIDEO INPUT & BATCH", "VIDEO-INVOER & BATCH") }
    var chooseVideo: String { t("Choose input video", "Kies invoervideo") }
    var chooseBatchVideos: String { t("Select multiple videos for batch processing", "Selecteer meerdere video's voor batchverwerking") }
    var noVideo: String { t("No video selected yet", "Nog geen video geselecteerd") }
    var videoOutputFolder: String { t("Automatically saved to Downloads/Improver", "Wordt automatisch opgeslagen in Downloads/Improver") }
    var batchProcess: String { t("Process batch", "Batch verwerken") }
    var enhancementSettings: String { t("ENHANCEMENT SETTINGS", "VERBETERINSTELLINGEN") }
    var outputResolution: String { t("Output resolution", "Uitvoerresolutie") }
    var scaleOriginal: String { t("1× · Original", "1× · origineel") }
    var aiInputQuality: String { t("AI input quality", "AI-invoerkwaliteit") }
    func aiSizeLabel(_ edge: Int) -> String {
        switch edge {
        case 320: return t("Turbo · max. 320 px (less detail)", "Turbo · max. 320 px (minder detail)")
        case 480: return t("Extra fast · max. 480 px", "Extra snel · max. 480 px")
        case 640: return t("Fast · max. 640 px", "Snel · max. 640 px")
        case 960: return t("Balanced · max. 960 px", "Gebalanceerd · max. 960 px")
        case 1280: return t("More detail · max. 1280 px", "Meer detail · max. 1280 px")
        default: return t("Automatic · recommended", "Automatisch · aanbevolen")
        }
    }
    var previewCompare: String { t("Compare preview", "Voorbeeld vergelijken") }
    var executionMethod: String { t("AI execution method", "AI-uitvoeringsmethode") }
    var hybrid: String { t("Adaptive hybrid video pipeline", "Adaptieve hybride videopijplijn") }
    var acceleration: String { t("Video AI acceleration", "Video-AI-versnelling") }
    var opticalFlow: String { t("Optical flow motion analysis (optional)", "Optische-flow bewegingsanalyse (optioneel)") }
    var temporalAI: String { t("Motion-compensated AI frame consistency (optional)", "Bewegingsgecompenseerde AI-frameconsistentie (optioneel)") }
    var denoise: String { t("Motion-aware temporal noise reduction (optional)", "Bewegingsbewuste temporele ruisonderdrukking (optioneel)") }
    var motionAdaptive: String { t("Motion-adaptive AI contribution (optional)", "Bewegingsadaptieve AI-bijdrage (optioneel)") }
    var processing: String { t("PROCESSING", "VERWERKEN") }
    var startProcessing: String { t("Start local AI processing", "Start lokale AI-verwerking") }
    var stopProcessing: String { t("Stop processing", "Stop verwerking") }
    var videoSaved: String { t("Done. Video saved to Downloads/Improver.", "Klaar. Video opgeslagen in Downloads/Improver.") }
    var videoCancelled: String { t("Processing cancelled.", "Verwerking geannuleerd.") }
    var privacyVideo: String { t("Everything is processed on this Mac. No videos are uploaded. Processing can take a long time. Video is processed at up to 60 fps and 4× scaling is only possible when the output stays within 8.3 megapixels (4K).", "Alles wordt op deze Mac verwerkt. Er worden geen video's geüpload. Verwerken kan lang duren. Video wordt verwerkt tot 60 fps en 4× vergroten kan alleen als de uitvoer binnen 8,3 megapixels (4K) blijft.") }
    func videoFrameProgress(_ done: Int, _ total: Int, eta: String? = nil) -> String {
        let base = t("Enhanced frames: \(done)/\(total)", "Verbeterde frames: \(done)/\(total)")
        guard let eta = eta else { return base }
        return base + t(" · about \(eta) left", " · nog ongeveer \(eta)")
    }
    func videoBatchProgress(_ index: Int, _ count: Int, _ done: Int, _ total: Int) -> String {
        t("Video \(index)/\(count) · frames \(done)/\(total)", "Video \(index)/\(count) · frames \(done)/\(total)")
    }
    var themeColor: String { t("Theme color", "Themakleur") }
    func tileProgress(_ done: Int, _ total: Int) -> String { t("Tile \(done)/\(total)", "Tegel \(done)/\(total)") }
    func batchProgress(_ index: Int, _ total: Int) -> String { t("Photo \(index)/\(total)", "Foto \(index)/\(total)") }
}
