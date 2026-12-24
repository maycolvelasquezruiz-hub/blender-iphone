import AVKit
import Photos
import SwiftUI

/// La miniatura guardada de algo que ya se bajó.
struct Recuerdo: View {
    var hecha: Hecha
    @State private var imagen: UIImage?
    var body: some View {
        ZStack {
            Color.hueco
            if let imagen { Image(uiImage: imagen).resizable().scaledToFill() } else { Image(systemName: hecha.icono).font(.title2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .topLeading) { IconoSitio(nombre: hecha.sitio, lado: 26).padding(8) }
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: hecha.icono).font(.caption.bold()).foregroundStyle(.white).padding(8).shadow(radius: 4)
        }
        .task(id: hecha.id) {
            guard let m = hecha.miniatura else { return }
            imagen = UIImage(contentsOfFile: Gestor.miniaturas.appending(path: m).path)
        }
    }
}

struct FilaTarea: View {
    @Environment(Central.self) private var central
    var tarea: Tarea
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Miniatura(direccion: tarea.hallazgo.miniatura, lado: 240).frame(width: 52, height: 66).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(tarea.hallazgo.titulo.isEmpty ? tarea.hallazgo.sitio : tarea.hallazgo.titulo).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text("\(tarea.hallazgo.sitio) · \(tarea.nombre)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            BarraDescarga(tarea: tarea)
        }
        .padding(14)
        .tarjeta()
    }
}

struct PantallaDescargas: View {
    @Environment(Gestor.self) private var gestor
    @Environment(Central.self) private var central
    @State private var viendo: Hecha?
    @State private var filtro = ""
    @State private var vaciar = false

    private var lista: [Hecha] { filtro.isEmpty ? gestor.hechas : gestor.hechas.filter { $0.sitio == filtro } }
    private var sitios: [String] { Array(Set(gestor.hechas.map(\.sitio))).sorted() }

    var body: some View {
        NavigationStack {
            Group {
                if gestor.hechas.isEmpty && gestor.tareas.isEmpty {
                    Vacio(icono: "arrow.down.circle", titulo: "Aún no bajas nada", texto: "Copia un enlace y abre Bajador: aquí queda todo lo que bajes.")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(gestor.tareas) { FilaTarea(tarea: $0) }
                            if sitios.count > 1 { filtros }
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                                ForEach(lista) { h in celda(h) }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 30)
                    }
                }
            }
            .background(Color.fondo)
            .navigationTitle("Descargas")
            .toolbar {
                if !gestor.hechas.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Más", systemImage: "ellipsis") {
                            Button("Limpiar esta lista", systemImage: "eraser", role: .destructive) { vaciar = true }
                        }
                    }
                }
            }
            .confirmationDialog("Solo se limpia esta lista. Tus fotos, videos y canciones no se borran.", isPresented: $vaciar, titleVisibility: .visible) {
                Button("Limpiar la lista", role: .destructive) { withAnimation { gestor.vaciar() } }
            }
            .fullScreenCover(item: $viendo) { Visor(hecha: $0) }
        }
    }

    private var filtros: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([""] + sitios, id: \.self) { s in
                    let esta = filtro == s
                    Button { withAnimation(.snappy) { filtro = s } } label: {
                        Text(s.isEmpty ? "Todo" : s).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 38)
                            .foregroundStyle(esta ? Color.sobreAcento : .primary)
                            .glassEffect(esta ? .regular.tint(.acento.opacity(0.9)).interactive() : .regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollClipDisabled()
    }

    private func celda(_ h: Hecha) -> some View {
        Button {
            if h.tipo == "audio", let c = Musica.uno.canciones.first(where: { $0.id == h.cancion }) { Musica.uno.tocar(c) } else { viendo = h }
        } label: {
            Recuerdo(hecha: h).aspectRatio(0.75, contentMode: .fit)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(h.sitio), \(h.titulo)")
        .accessibilityIdentifier("hecha")
        .contextMenu {
            Button("Ver la publicación", systemImage: "link") { central.ver(h.enlace) }
            Button("Copiar el enlace", systemImage: "doc.on.doc") { UIPasteboard.general.string = h.enlace }
            Button("Quitar de la lista", systemImage: "eraser", role: .destructive) { withAnimation { gestor.quitar(h) } }
        } preview: {
            VStack(alignment: .leading, spacing: 8) {
                Recuerdo(hecha: h).frame(width: 260, height: 340)
                Text(h.titulo).font(.subheadline.weight(.semibold)).lineLimit(3)
                Text([h.autor, h.medida, Medida.peso(h.peso)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 260)
            .padding(14)
        }
    }
}

/// Abre lo que quedó guardado en Fotos.
struct Visor: View {
    let hecha: Hecha
    @Environment(\.dismiss) private var cerrar
    @State private var cosas: [PHAsset] = []
    @State private var listo = false
    @State private var pagina = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if cosas.isEmpty, listo {
                    Vacio(icono: "photo.badge.exclamationmark", titulo: "Ya no está en Fotos", texto: "La borraste de tu galería o Bajador no tiene permiso para verla.")
                } else {
                    TabView(selection: $pagina) {
                        ForEach(Array(cosas.enumerated()), id: \.element.localIdentifier) { n, a in CosaDeFotos(cosa: a, activa: pagina == n).tag(n) }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .ignoresSafeArea()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cerrar", systemImage: "xmark") { cerrar() }.accessibilityIdentifier("cerrar") }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(hecha.sitio).font(.headline)
                        if cosas.count > 1 { Text("\(pagina + 1) de \(cosas.count)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Más", systemImage: "ellipsis") {
                        Button("Abrir en Fotos", systemImage: "photo.on.rectangle") { if let u = URL(string: "photos-redirect://") { UIApplication.shared.open(u) } }
                        Button("Ver la publicación", systemImage: "link") { cerrar(); Central.uno.ver(hecha.enlace) }
                    }
                }
            }
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .task {
            cosas = Guardador.cosas(hecha.ids)
            listo = true
        }
    }
}

struct CosaDeFotos: View {
    let cosa: PHAsset
    let activa: Bool
    @State private var imagen: UIImage?
    @State private var video: AVPlayer?

    var body: some View {
        ZStack {
            if let imagen { Image(uiImage: imagen).resizable().scaledToFit() }
            if let video { VideoPlayer(player: video).onAppear { if activa { video.play() } }.onDisappear { video.pause() } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) { if cosa.mediaSubtypes.contains(.photoLive) { InsigniaViva().padding(20).padding(.bottom, 40) } }
        .accessibilityIdentifier(cosa.mediaSubtypes.contains(.photoLive) ? "cosa-viva" : cosa.mediaType == .video ? "cosa-video" : "cosa-foto")
        .onChange(of: activa) { _, si in si ? video?.play() : video?.pause() }
        .task {
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(for: cosa, targetSize: CGSize(width: 1500, height: 1500), contentMode: .aspectFit, options: o) { i, _ in
                if let i { imagen = i }
            }
            if cosa.mediaType == .video {
                PHImageManager.default().requestPlayerItem(forVideo: cosa, options: nil) { i, _ in
                    guard let i else { return }
                    Task { @MainActor in
                        try? AVAudioSession.sharedInstance().setCategory(.playback)
                        video = AVPlayer(playerItem: i)
                    }
                }
            }
        }
    }
}
