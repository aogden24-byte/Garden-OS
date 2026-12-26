import SwiftUI

/// Reference pictures for the pests and animals in Care. The pictures are in the asset catalog as `ref-<id>`.
/// They come from Wikimedia Commons; each keeps its author and license, shown under the picture and in PHOTO-CREDITS.md.
enum ReferencePhotos {
    struct Photo {
        let shows: String
        let author: String
        let license: String
        let source: String
        var credit: String { "Photo: \(author), \(license), via Wikimedia Commons" }
    }

    static func photo(_ id: String) -> Photo? { all[id] }

    static let all: [String: Photo] = [
        "aphid": Photo(shows: "A colony clustered on a stem (these are yellow oleander aphids; most garden aphids are green or black)", author: "Alvesgaspar", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Aphids_September_2008-1.jpg"),
        "armadillo": Photo(shows: "A nine-banded armadillo", author: "Aramburu Carlos", license: "CC BY 4.0", source: "https://commons.wikimedia.org/wiki/File:Dasypus_novemcinctus_en_Zool%C3%B3gico_de_Paraguan%C3%A1.jpg"),
        "armyworm": Photo(shows: "The caterpillar on a corn leaf", author: "Frank Peairs, Colorado State University, Bugwood.org", license: "CC BY 3.0 us", source: "https://commons.wikimedia.org/wiki/File:Spodoptera_frugiperda_caterpillar01.jpg"),
        "beanleafroller": Photo(shows: "The caterpillar, with its big dark head, inside a rolled bean leaf", author: "Mike Boone", license: "CC BY-SA 2.5", source: "https://commons.wikimedia.org/wiki/File:Urbanus_proteus1.jpg"),
        "birds": Photo(shows: "A northern mockingbird", author: "Rhododendrites", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Mockingbird_in_Bay_Ridge_(85082).jpg"),
        "blight": Photo(shows: "Early blight: brown spots with target-like rings on a tomato leaf", author: "Clemson University - USDA Cooperative Extension Slide Series", license: "CC BY 3.0 us", source: "https://commons.wikimedia.org/wiki/File:Alternaria_solani_-_leaf_lesions.jpg"),
        "cabbagelooper": Photo(shows: "The pale green caterpillar, which moves by arching its back", author: "Lua Eva Blue", license: "CC BY 3.0", source: "https://commons.wikimedia.org/wiki/File:Cabbage_looper_caterpillar.jpg"),
        "cottonrat": Photo(shows: "A hispid cotton rat", author: "Chuck Homler d/b/a Focus On Wildlife", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Hispid_cotton_rat_(Sigmodon_hispidus)_-_National_Butterfly_Center_-_Mission_-_Texas_-_USA.jpg"),
        "cucumberbeetle": Photo(shows: "A spotted cucumber beetle on a flower", author: "Rhododendrites", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Spotted_cucumber_beetle_(72669).jpg"),
        "diamondback": Photo(shows: "The adult moth at rest. Its caterpillars are small, green and wriggle backward when touched", author: "David McClenaghan, CSIRO", license: "CC BY 3.0", source: "https://commons.wikimedia.org/wiki/File:CSIRO_ScienceImage_1144_Diamond_back_moth_Plutella_xylostella.jpg"),
        "downymildew": Photo(shows: "Yellow, angular patches on the top of a cucumber leaf", author: "Christian Hummert (Ixitixel)", license: "CC BY-SA 3.0", source: "https://commons.wikimedia.org/wiki/File:Falscher_Mehltau.jpg"),
        "earworm": Photo(shows: "The caterpillar feeding at the tip of an ear of corn", author: "cyanocorax", license: "CC BY-SA 2.0", source: "https://commons.wikimedia.org/wiki/File:Helicoverpa_zea_larva.jpg"),
        "fireant": Photo(shows: "Worker ants, enlarged", author: "Stephen Ausmus", license: "Public domain", source: "https://commons.wikimedia.org/wiki/File:Fire_ants_01.jpg"),
        "fleabeetle": Photo(shows: "Adults and the small round holes they chew in a leaf", author: "James K. Lindsey", license: "CC BY-SA 3.0", source: "https://commons.wikimedia.org/wiki/File:Phyllotreta.vittula.jpg"),
        "hornworm": Photo(shows: "The caterpillar on a tomato stem, with the horn at its tail end", author: "Ljessee123", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Tomato_Hornworm_eating_tomato_plant.jpg"),
        "leafminer": Photo(shows: "Pale winding tunnels inside the leaves of a young tomato plant", author: "N3v3rl4nd", license: "Public domain", source: "https://commons.wikimedia.org/wiki/File:Leaf-miner-tomato.jpg"),
        "nematode": Photo(shows: "Roots swollen with the knots (galls) the nematodes cause", author: "Wikimedia Commons contributor", license: "Public domain", source: "https://commons.wikimedia.org/wiki/File:Nematode_nodules.jpg"),
        "parsleyworm": Photo(shows: "The striped caterpillar on dill. It becomes a black swallowtail butterfly", author: "Agdipasquale", license: "CC0", source: "https://commons.wikimedia.org/wiki/File:Papilio_polyxenes_(black_swallowtail)_caterpillar_on_Anthem_graveolens_(dill).jpg"),
        "pepperweevil": Photo(shows: "An adult weevil, greatly enlarged. It is about an eighth of an inch long", author: "Macotulio Soto Hernández, Robert W. Jones, Pedro Reyes Castillo", license: "CC BY 3.0", source: "https://commons.wikimedia.org/wiki/File:ZooKeys_-_Anthonomus_eugenii.jpg"),
        "pickleworm": Photo(shows: "Entry holes bored into a cucumber", author: "Plant pests and diseases", license: "CC0", source: "https://commons.wikimedia.org/wiki/File:DSC05462_pickle_worm_cucumber.jpg"),
        "pocketgopher": Photo(shows: "A southeastern pocket gopher", author: "Enwebb", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Geomys_pinetis.jpg"),
        "powderymildew": Photo(shows: "White powdery patches on a squash leaf", author: "Schlaghecken Josef", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Zucchini_Echter-Mehltau_Schlaghecken.jpg"),
        "rabbit": Photo(shows: "An eastern cottontail", author: "StBlueD", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Eastern_cottontail_(Sylvilagus_floridanus)_foraging_on_ground_vegetation.jpg"),
        "raccoon": Photo(shows: "A raccoon", author: "Rhododendrites", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Raccoon_in_Central_Park_(35264).jpg"),
        "roofrat": Photo(shows: "A roof rat (black rat)", author: "Davidvraju", license: "CC0", source: "https://commons.wikimedia.org/wiki/File:House_Rat_David_Raju.jpg"),
        "slug": Photo(shows: "A slug on damp ground", author: "gailhampshire from Cradley, Malvern, U.K", license: "CC BY 2.0", source: "https://commons.wikimedia.org/wiki/File:Arion_vulgaris_(33735459500).jpg"),
        "spidermite": Photo(shows: "One mite, greatly enlarged. To the eye they are moving specks with fine webbing", author: "Gilles San Martin from Namur, Belgium", license: "CC BY-SA 2.0", source: "https://commons.wikimedia.org/wiki/File:Tetranychus_urticae_(4883560779).jpg"),
        "squirrel": Photo(shows: "An eastern gray squirrel", author: "JeffreyGammon", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:EasternGraySquirrel_GAm.jpg"),
        "stinkbug": Photo(shows: "An adult southern green stink bug", author: "Didier Descouens", license: "CC BY-SA 3.0", source: "https://commons.wikimedia.org/wiki/File:Nezara_viridula_MHNT_verte.jpg"),
        "sweetpotatoweevil": Photo(shows: "An adult weevil, enlarged. It looks like a large ant", author: "Graham Wise from Brisbane, Australia", license: "CC BY 2.0", source: "https://commons.wikimedia.org/wiki/File:Cylas_formicarius_(14576849194).jpg"),
        "thrips": Photo(shows: "Adults, greatly enlarged. To the eye they are slivers about a sixteenth of an inch long", author: "Frank Peairs, Colorado State University, Bugwood.org", license: "CC BY 3.0", source: "https://commons.wikimedia.org/wiki/File:Frankliniella_occidentalis_5364132-LGPT.jpg"),
        "vineborer": Photo(shows: "The white grub inside a squash stem that has been cut open", author: "NY State IPM Program at Cornell University from New York, USA", license: "CC BY-SA 2.0", source: "https://commons.wikimedia.org/wiki/File:Squash_vine_borer_larva_in_zucchini,_Abby_Seaman,_NYS_IPM_Program_(33913597894).jpg"),
        "whitefly": Photo(shows: "Tiny white adults on the underside of a leaf", author: "Wee Hong", license: "CC BY-SA 4.0", source: "https://commons.wikimedia.org/wiki/File:Bemisia_tabaci_under_leaf_of_eggplant.jpg"),
        "wireworm": Photo(shows: "The hard, shiny yellow-brown grub in soil", author: "ZATRIPPIT", license: "CC0", source: "https://commons.wikimedia.org/wiki/File:Click_beetle_larvae.jpg"),
    ]
}

/// A large reference picture with a line saying what it shows and who took it.
struct ReferencePicture: View {
    let id: String
    var maxHeight: CGFloat = 380

    var body: some View {
        if let p = ReferencePhotos.photo(id) {
            VStack(alignment: .leading, spacing: 6) {
                Image("ref-\(id)")
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: maxHeight)
                    .background(Color.black.opacity(0.25))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel(p.shows)
                Text(p.shows).font(.callout)
                if let url = URL(string: p.source) {
                    Link(p.credit, destination: url).font(.caption2).foregroundStyle(.secondary)
                        .help("Open the original picture and its license")
                }
            }
        }
    }
}
