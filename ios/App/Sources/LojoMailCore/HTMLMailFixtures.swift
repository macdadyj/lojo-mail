import Foundation

/// Synthetic HTML messages for the reader. No real personal data, photos, or addresses.
public enum HTMLMailFixtures {
    public static let cidContentId = "badge@fixture.example"
    public static let heroBase64 = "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"
    public static let badgeBase64 = "iVBORw0KGgoAAAANSUhEUgAAAKAAAACgCAIAAAAErfB6AAAC9klEQVR42u3d25HbMAwFUPSRdtJxekoDKcBJBRlLfAHgucP/FXF8KY/HK8dHWieMALAAFsACWAALYAEMWAALYAG8Pb9+/gBc2298Ae4m2tg7uPaWDq69pYNrb+lA25s5uPaWDrS9mYNub+O4jfbz5/dVzNGP9h/hyGrGHA10B0U3eF8KnNl1uvRdwIVc50pfAVyXdgpzc+AGtOPMbYE70Q4ydwPuSpufORLqlqMdYS4PfJVuQuOg29s4kui2oX3N3Bm4pe5T42LAdJMYB93exnFK9xLaF8ypgelmMz4AfK3u98ZJgdU3YYmDbm/joNvbONx6e9+Mg25vY8CA6VY2Drq9jdcCw5tlfABYfUuUONS3d4kBA6Zb2RgwYLqVjQEDfggMaanxcmD1rVXiUN/eJQYM2Plc+ZQO9e1dYsCAnc+VT+lQ394lBgwYMGDA5YG9wyr6PivUt3eJAQMGDJgEYAuwBRgwYMCAAQO+C5huXWMN1mDAgEkAtgBbgAEDBgwYMGDAgG8CZlz+W5VK7IvvSABbgK2kwIzL/3+wEnuEA5jWwIyznc+ek9W8voABO6Urn8+eNtu8vp4X3by+gAEzrqwLGDDjyrqAAQ8AM56oewBYifPX9+P3g3vX9+MXwHvrTgBmnFkXMGDGlXW3AjN+qpsImHFO3ZnAjBPqTgZ2M85z6z0JfLPx5vrOB2acSncJ8PfG9zA/GMjsLAFmnER3ITDjDLpZgLsaP5tAOeCnxp2YH298WdYC32mcR3cH8G3GqXQ3Ab8wrsj8Zo/rswm4N3NO2gPA74wzM7/czsbsBn5tnI35/S725gDwiHEG5qGL354zwOPM+6VHr/ZQTgKPG2+QnnOF53IYeJbxRO/513M054EXMf+Hf9/fSpAswJuZb6DNCNzDONU80wGXZk44yaTAtaQzDzA7cHLm/KOrAZxNutDEigGfla44qKrAO6VLz6c88JLPPhulG/A3r4Cr9nsd8G0BDFgAC2ABLIAFsAAGLIClRv4Cvm5ZdUPW9tkAAAAASUVORK5CYII="

    public static var heroPNG: Data { Data(base64Encoded: heroBase64) ?? Data() }
    public static var badgePNG: Data { Data(base64Encoded: badgeBase64) ?? Data() }

    /// A 760px newsletter with a hero, a remote photo URL, and an inline cid image.
    public static let wideNewsletter = """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><title>Harbor market</title></head>
    <body bgcolor="#FFFFFF" style="background-color:#FFFFFF;color:#241C18">
    <table width="760" bgcolor="#FFFFFF" style="width:760px;background-color:#FFFFFF;color:#241C18">
    <tr><td colspan="2">
    <img id="hero" src="data:image/png;base64,\(heroBase64)" width="720" height="200" alt="Harbor at noon">
    </td></tr>
    <tr>
    <td id="edge-left" width="380" style="color:#241C18">Harbor stalls open at eight.</td>
    <td id="edge-right" width="380" align="right" style="color:#241C18">Lighthouse tours leave at four.</td>
    </tr>
    <tr><td colspan="2">
    <img id="badge" src="cid:\(cidContentId)" width="160" height="160" alt="Market badge">
    <p style="color:#241C18">The wide sheet is 760 pixels so a phone has to fit it.</p>
    </td></tr>
    </table>
    </body>
    </html>
    """

    public static let darkPalette = """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><title>Night market</title></head>
    <body style="background-color:#121212;color:#F5F5F5">
    <h1 style="color:#FFFFFF">Night market</h1>
    <p style="color:#F5F5F5">The stall lights stay warm against the dark page.</p>
    </body>
    </html>
    """

    public static let lightPalette = """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><title>Morning market</title></head>
    <body bgcolor="#FFFFFF" text="#1A1A1A" style="background-color:#FFFFFF;color:#1A1A1A">
    <h1 style="color:#1A1A1A">Morning market</h1>
    <p style="color:#1A1A1A">The bread is on the front table and the awning is white.</p>
    </body>
    </html>
    """

    public static let colorless = """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><title>Plain note</title></head>
    <body>
    <p>A note with no colors of its own, just the words.</p>
    </body>
    </html>
    """

    public static let textWithoutBackground = """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><title>Ink only</title></head>
    <body style="color:#222222">
    <p style="color:#222222">This note names a text color and no background.</p>
    </body>
    </html>
    """

    public static let backgroundWithoutText = """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><title>Ground only</title></head>
    <body style="background-color:#0D0D0D">
    <p>This note names a dark background and no text color.</p>
    </body>
    </html>
    """

    public static let plainText = """
    The stall list is on the table.
    Nothing here is markup, and every line stays readable.
    """
}
