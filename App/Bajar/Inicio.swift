import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct Inicio: View {
    @Environment(Central.self) private var central
    @Environment(Gestor.self) private var gestor
    @State private var texto = ""
    @State private var resultados: [Entrada]?
    @State private var buscando = false
    @State private var fallo: String?
    @FocusState private var escribiendo: Bool

    var body: some View {
        @Bindable var central = central
        NavigationStack(path: $central.ruta) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    campo
                    if let c = central.copiado { elCopiado(c) }
                    if buscando || resultados != nil || fallo != nil { losResultados } else {
                        paginas
                        if !gestor.tareas.isEmpty { enCurso }
                        if !gestor.hechas.isEmpty { recientes } else { comoFunciona }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.immediately)
            .background { FondoSuave() }
            .navigationTitle("Bajar")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Central.Lugar.self) { _ in PantallaDescargas() }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .init("recorrido-buscar"))) { n in
                texto = n.object as? String ?? ""
                texto.isEmpty ? limpiar() : ir()
            }
            #endif
            .toolbar {
                TituloIzquierda("Bajar")
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Navegador", systemImage: "safari") { central.navegar() }.accessibilityIdentifier("navegador")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Ajustes", systemImage: "gearshape") { central.ajustes() }.accessibilityIdentifier("ajustes")
                }
            }
        }
    }

    private var campo: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Pega un enlace o busca", text: $texto)
                .focused($escribiendo)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(ir)
                .accessibilityIdentifier("campo")
            if texto.isEmpty && resultados == nil && fallo == nil {
                PasteButton(supportedContentTypes: [.url, .plainText], payloadAction: pegar)
                .labelStyle(.titleOnly).buttonBorderShape(.capsule).tint(.pegar)
            } else {
                Button("Borrar", systemImage: "xmark.circle.fill") { limpiar() }.labelStyle(.iconOnly).foregroundStyle(.secondary).font(.title3).padding(.trailing, 6)
            }
        }
        .padding(.leading, 18).padding(.trailing, 8)
        .frame(height: 58)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.top, 6)
    }

    /// Copiaste un enlace de una página poco común: se ofrece sin abrirlo solo.
    private func elCopiado(_ c: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "link").font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                Text("Copiaste un enlace").font(.subheadline.weight(.semibold))
                Text(URL(string: c)?.host() ?? c).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Ver") { central.ver(c) }.font(.subheadline.weight(.semibold)).buttonStyle(.plain)
                .padding(.horizontal, 18).frame(height: 38).encima(Capsule())
            Button("Quitar", systemImage: "xmark") { withAnimation { central.copiado = nil } }
                .labelStyle(.iconOnly).font(.footnote.bold()).foregroundStyle(.secondary).buttonStyle(.plain).frame(width: 30, height: 38)
        }
        .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 12)
        .tarjeta(22)
    }

    private var paginas: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 18) {
            ForEach(Sitio.todos) { s in
                Button {
                    central.navegar(URL(string: s.portada))
                } label: {
                    VStack(spacing: 8) {
                        IconoSitio(nombre: s.nombre, lado: 58)
                        Text(s.nombre).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sitio-\(s.nombre)")
            }
        }
        .padding(.vertical, 20).padding(.horizontal, 8)
        .tarjeta(28)
    }

    private var enCurso: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bajando").font(.title3.bold())
            ForEach(gestor.tareas) { t in FilaTarea(tarea: t) }
        }
    }

    private var recientes: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recientes").font(.title3.bold())
                Spacer()
                Button("Ver todo") { central.ruta = [.descargas] }.font(.subheadline.weight(.semibold)).accessibilityIdentifier("ver-todo")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(gestor.hechas.prefix(12)) { h in
                        Button { central.abrir(h) } label: { Recuerdo(hecha: h).frame(width: 118, height: 158) }.buttonStyle(.plain)
                            .accessibilityLabel("\(h.sitio), \(h.titulo)")
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private var comoFunciona: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Cómo funciona").font(.title3.bold())
            paso("link", "Copia un enlace", "En TikTok, Facebook, Instagram o donde sea: Compartir › Copiar enlace.")
            paso("eye", "Mira antes de bajar", "Entra aquí y sale la foto o el video.")
            paso("arrow.down.circle", "Elige y baja", "Calidad, fotos o solo la música. Va directo a tu galería, en su álbum.")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tarjeta(28)
    }

    private func paso(_ icono: String, _ titulo: String, _ texto: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icono).font(.title3.weight(.medium)).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.body.weight(.semibold))
                Text(texto).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var losResultados: some View {
        if buscando {
            ProgressView("Buscando…").frame(maxWidth: .infinity).padding(.top, 60)
        } else if let fallo {
            Vacio(icono: "wifi.exclamationmark", titulo: "No pude buscar", texto: fallo).padding(.top, 40)
        } else if let resultados, resultados.isEmpty {
            Vacio(icono: "magnifyingglass", titulo: "Sin resultados", texto: "Prueba con otras palabras.").padding(.top, 40)
        } else {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(resultados ?? []) { e in
                    Button { if let l = e.enlace { central.ver(l) } } label: { FilaEntrada(entrada: e) }.buttonStyle(.plain)
                }
            }
        }
    }

    /// Pegar con este botón no pregunta nada. Algunas apps copian el enlace como texto y otras como dirección.
    private func pegar(_ cosas: [NSItemProvider]) {
        func usar(_ t: String?) {
            guard let t else { return }
            Task { @MainActor in
                texto = t
                ir()
            }
        }
        if let c = cosas.first(where: { $0.canLoadObject(ofClass: URL.self) }) {
            _ = c.loadObject(ofClass: URL.self) { u, _ in usar(u?.absoluteString) }
        } else if let c = cosas.first(where: { $0.canLoadObject(ofClass: String.self) }) {
            _ = c.loadObject(ofClass: String.self) { t, _ in usar(t) }
        }
    }

    private func limpiar() {
        texto = ""
        resultados = nil
        fallo = nil
        escribiendo = false
    }

    private func ir() {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        escribiendo = false
        if Central.enlace(en: t) != nil {
            texto = ""
            central.ver(t)
            return
        }
        buscando = true
        fallo = nil
        Task {
            do { resultados = try await Motor.uno.pedir("buscar", ["texto": t], como: Resultados.self).entradas }
            catch { fallo = (error as? Fallo)?.texto ?? error.localizedDescription }
            buscando = false
        }
    }
}
