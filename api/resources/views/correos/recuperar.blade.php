<!doctype html>
<html lang="es">
<head>
    <meta charset="utf-8">
    <title>Código para cambiar tu contraseña</title>
</head>
<body style="font-family: Arial, sans-serif; color: #1d2321; line-height: 1.5;">
    <p>Hola {{ $nombre }},</p>
    <p>Pediste cambiar tu contraseña de MDR Market. Este es tu código:</p>
    <p style="font-size: 32px; font-weight: bold; letter-spacing: 6px; margin: 16px 0;">{{ $codigo }}</p>
    <p>Escríbelo en la app junto con tu contraseña nueva. Vale por {{ $minutos }} minutos.</p>
    <p>Si tú no lo pediste, ignora este correo: tu contraseña sigue igual.</p>
    <p>MDR Market</p>
</body>
</html>
