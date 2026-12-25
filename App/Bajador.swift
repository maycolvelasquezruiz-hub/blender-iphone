import SwiftUI

@main
struct BajadorApp: App {
    @Environment(\.scenePhase) private var fase

    init() {
        Motor.uno.prender()
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = UIColor(Color.acento)
    }

    var body: some Scene {
        WindowGroup {
            Raiz()
                .environment(Central.uno)
                .environment(Gestor.uno)
                .environment(Musica.uno)
                .environment(Navegador.uno)
                .tint(.acento)
                .onOpenURL { Central.uno.abrir($0) }
                #if DEBUG
                .task { Recorrido.empezar() }
                #endif
        }
        .onChange(of: fase) { _, n in
            #if DEBUG
            Recorrido.di("fase: \(n)")
            #endif
            guard n == .active, !ProcessInfo.processInfo.arguments.contains("-sin-portapapeles") else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(350))   // el portapapeles tarda un instante en estar
                Central.uno.mirarPortapapeles()
            }
        }
    }
}

struct Raiz: View {
    @Environment(Central.self) private var central
    @Environment(Gestor.self) private var gestor
    @Environment(Musica.self) private var musica

    var body: some View {
        @Bindable var central = central
        @Bindable var musica = musica
        TabView(selection: $central.pestana) {
            Tab("Inicio", systemImage: "house.fill", value: .inicio) { Inicio() }
            Tab("Navegador", systemImage: "safari.fill", value: .navegador) { PantallaNavegador() }
            Tab("Descargas", systemImage: "arrow.down.circle.fill", value: .descargas) { PantallaDescargas() }
                .badge(gestor.tareas.count)
            Tab("Música", systemImage: "music.note", value: .musica) { PantallaMusica() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: musica.actual != nil) { MiniReproductor() }
        .sheet(isPresented: $central.viendoEnlace, onDismiss: { central.yaCerro() }) {
            if let m = central.mirado { VistaPrevia(mirando: m).id(m.id) }
        }
        .sheet(isPresented: $central.ajustes) { Ajustes() }
        .fullScreenCover(item: $central.viendo) { Visor(hecha: $0) }
        .sheet(isPresented: $musica.abierta) { Sonando() }
        .sensoryFeedback(.success, trigger: gestor.recien?.id) { _, n in n != nil }
    }
}
